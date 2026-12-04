//
//  SwiftDataCategoryExampleRepositoryTests.swift
//  SpendLearning
//
//  Created by 김성훈 on 12/4/26.
//

import Testing
import Foundation
import SwiftData

@Suite("SwiftDataCategoryExampleRepository")
@MainActor
struct SwiftDataCategoryExampleRepositoryTests {

    private let food = UUID()
    private let cafe = UUID()
    private let modelA = "model-a"
    private let modelB = "model-b"

    private func makeSUT(seedJSON: String? = nil) throws -> SwiftDataCategoryExampleRepository {
        let container = try ModelContainer(
            for: Schema(versionedSchema: SpendLearningSchemaV2.self),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        var seedURL: URL?
        if let seedJSON {
            let url = FileManager.default.temporaryDirectory.appending(path: "seed-\(UUID().uuidString).json")
            try Data(seedJSON.utf8).write(to: url)
            seedURL = url
        }
        return SwiftDataCategoryExampleRepository(
            modelContext: ModelContext(container),
            userDefaults: UserDefaults(suiteName: "SwiftDataCategoryExampleRepositoryTests-\(UUID().uuidString)")!,
            seedURL: seedURL
        )
    }

    private func example(
        _ memo: String,
        category: UUID,
        vector: [Float] = [0.6, 0.8],
        source: CategoryExample.Source = .user,
        updatedAt: Date = Date(timeIntervalSince1970: 100)
    ) -> CategoryExample {
        CategoryExample(memo: memo, categoryID: category, vector: vector, source: source, updatedAt: updatedAt)
    }

    // MARK: - 저장/조회

    @Test("저장한 벡터를 같은 모델 식별자로 조회하면 그대로 돌려준다")
    func roundTripsVector() async throws {
        let sut = try makeSUT()
        try await sut.upsert([example("스타벅스", category: cafe, vector: [0.6, -0.8])], modelIdentifier: modelA)

        let examples = try await sut.fetchExamples(currentModelIdentifier: modelA)

        #expect(examples.count == 1)
        #expect(examples.first?.vector == [0.6, -0.8])
        #expect(examples.first?.categoryID == cafe)
        #expect(examples.first?.source == .user)
    }

    @Test("다른 모델로 만든 벡터는 빈 벡터로 돌려주고 재임베딩 대상으로 조회된다")
    func outdatedVectorsAreHidden() async throws {
        let sut = try makeSUT()
        try await sut.upsert([example("스타벅스", category: cafe)], modelIdentifier: modelA)

        let examples = try await sut.fetchExamples(currentModelIdentifier: modelB)
        let outdated = try await sut.fetchOutdatedExamples(currentModelIdentifier: modelB)

        #expect(examples.first?.vector == [])
        #expect(examples.first?.memo == "스타벅스")
        #expect(outdated.map(\.memo) == ["스타벅스"])
    }

    @Test("재임베딩한 벡터로 교체하면 더 이상 재임베딩 대상이 아니다")
    func updateVectorsReplacesModel() async throws {
        let sut = try makeSUT()
        try await sut.upsert([example("스타벅스", category: cafe)], modelIdentifier: modelA)
        let outdated = try await sut.fetchOutdatedExamples(currentModelIdentifier: modelB)

        try await sut.updateVectors([outdated[0].id: [1, 0]], modelIdentifier: modelB)

        #expect(try await sut.fetchOutdatedExamples(currentModelIdentifier: modelB).isEmpty)
        #expect(try await sut.fetchExamples(currentModelIdentifier: modelB).first?.vector == [1, 0])
    }

    // MARK: - upsert

    @Test("같은 메모·카테고리·출처는 중복 저장하지 않고 최근 시각만 갱신한다")
    func upsertDeduplicates() async throws {
        let sut = try makeSUT()
        try await sut.upsert([example("스타벅스", category: cafe, updatedAt: Date(timeIntervalSince1970: 100))], modelIdentifier: modelA)
        try await sut.upsert([example(" 스타벅스  ", category: cafe, updatedAt: Date(timeIntervalSince1970: 200))], modelIdentifier: modelA)
        try await sut.upsert([example("스타벅스", category: cafe, updatedAt: Date(timeIntervalSince1970: 150))], modelIdentifier: modelA)

        let examples = try await sut.fetchExamples(currentModelIdentifier: modelA)

        #expect(examples.count == 1)
        #expect(examples.first?.updatedAt == Date(timeIntervalSince1970: 200))
    }

    @Test("메모가 같아도 카테고리나 출처가 다르면 따로 저장한다")
    func upsertKeepsDifferentCategoryOrSource() async throws {
        let sut = try makeSUT()
        try await sut.upsert([
            example("이마트", category: food),
            example("이마트", category: cafe),
            example("이마트", category: food, source: .seed),
        ], modelIdentifier: modelA)

        #expect(try await sut.fetchExamples(currentModelIdentifier: modelA).count == 3)
    }

    // MARK: - 삭제

    @Test("존재하지 않는 카테고리의 예시만 지운다")
    func deleteExamplesNotInCategories() async throws {
        let sut = try makeSUT()
        try await sut.upsert([example("점심", category: food), example("라떼", category: cafe)], modelIdentifier: modelA)

        try await sut.deleteExamples(notIn: [food])

        #expect(try await sut.fetchExamples(currentModelIdentifier: modelA).map(\.categoryID) == [food])
    }

    @Test("학습 초기화는 사용자 예시만 지우고 시드는 남긴다")
    func deleteUserExamplesKeepsSeeds() async throws {
        let sut = try makeSUT()
        try await sut.upsert([
            example("점심", category: food, source: .user),
            example("라떼", category: cafe, source: .seed),
        ], modelIdentifier: modelA)

        try await sut.deleteUserExamples()

        let examples = try await sut.fetchExamples(currentModelIdentifier: modelA)
        #expect(examples.map(\.source) == [.seed])
        #expect(try await sut.hasSeedExamples())
    }

    // MARK: - 시드 / 플래그

    @Test("시드 파일을 메모와 카테고리 이름으로 읽는다")
    func loadSeedEntries() throws {
        let sut = try makeSUT(seedJSON: #"[{"memo":"스타벅스","category":"카페/간식"}]"#)

        #expect(try sut.loadSeedEntries() == [CategorySeedEntry(memo: "스타벅스", categoryName: "카페/간식")])
    }

    @Test("시드 파일이 없으면 에러를 던진다")
    func loadSeedEntriesWithoutFileThrows() throws {
        let sut = try makeSUT()

        #expect(throws: CategoryExampleRepositoryError.self) { try sut.loadSeedEntries() }
    }

    @Test("기존 지출 가져오기 완료 여부를 기록한다")
    func expenseHistoryImportedFlag() async throws {
        let sut = try makeSUT()
        #expect(sut.isExpenseHistoryImported == false)
        #expect(try await sut.hasSeedExamples() == false)

        sut.markExpenseHistoryImported()

        #expect(sut.isExpenseHistoryImported)
    }
}
