//
//  CategorySuggestionUseCaseTests.swift
//  SpendLearning
//
//  Created by 김성훈 on 12/4/26.
//

import Testing
import Foundation
import SwiftData

// MARK: - Test Doubles

/// 메모별로 정해 둔 벡터를 돌려주는 가짜 임베딩
actor FakeTextEmbedding: TextEmbeddingProtocol {
    let modelIdentifier: String?
    private(set) var isReady = false
    private(set) var embeddedTexts: [String] = []
    private let failsToPrepare: Bool
    private let vectors: [String: [Float]]
    private let defaultVector: [Float]

    init(
        modelIdentifier: String = "fake-model",
        vectors: [String: [Float]],
        defaultVector: [Float] = [0.6, -0.8],
        failsToPrepare: Bool = false
    ) {
        self.modelIdentifier = modelIdentifier
        self.vectors = vectors
        self.defaultVector = defaultVector
        self.failsToPrepare = failsToPrepare
    }

    func prepare() async throws {
        if failsToPrepare { throw TextEmbeddingError.assetsUnavailable }
        isReady = true
    }

    func embed(_ text: String) async throws -> [Float] {
        guard isReady else { throw TextEmbeddingError.notPrepared }
        embeddedTexts.append(text)
        return vectors[CategoryExample.normalize(text)] ?? defaultVector
    }
}

final class StubCategoryRepositoryForSuggestion: CategoryRepositoryProtocol {
    var categories: [Category]

    init(categories: [Category]) { self.categories = categories }

    func fetchCategories() async throws -> [Category] { categories }
    func addCategory(name: String, emoji: String) async throws {}
    func updateCategory(_ category: Category, name: String, emoji: String) async throws {}
    func deleteCategory(_ category: Category) async throws {}
    func resetToDefault() async throws {}
    func reorderCategories(_ categories: [Category]) async throws {}
}

final class StubExpenseRepositoryForSuggestion: ExpenseRepositoryProtocol {
    var expenses: [Expense] = []

    func fetchExpenses(year: Int, month: Int) async -> [Expense] { [] }
    func fetchAllExpenses() async -> [Expense] { expenses }
    func addExpense(_ expense: Expense) async {}
    func deleteExpense(_ expense: Expense) async {}
    func deleteAll() async {}
}

// MARK: - Tests

@Suite("CategorySuggestionUseCase")
@MainActor
struct CategorySuggestionUseCaseTests {

    private let food = Category(name: "식비", emoji: "🍚")
    private let cafe = Category(name: "카페/간식", emoji: "☕️")
    private let etc = Category(name: "기타", emoji: "📦", isDeletable: false)

    /// "교통"은 현재 카테고리에 없으므로 시드 적재 시 건너뛴다.
    private let seedJSON = """
    [
      {"memo": "김치찌개", "category": "식비"},
      {"memo": "라떼", "category": "카페/간식"},
      {"memo": "택시", "category": "교통"}
    ]
    """

    private let vectors: [String: [Float]] = [
        "김치찌개": [1, 0],
        "점심": [0.96, 0.28],
        "라떼": [0, 1],
        "점심 김치찌개": [0.8, 0.6],
    ]

    private struct SUT {
        let useCase: CategorySuggestionUseCase
        let exampleRepository: SwiftDataCategoryExampleRepository
        let categoryRepository: StubCategoryRepositoryForSuggestion
        let expenseRepository: StubExpenseRepositoryForSuggestion
        let embedding: FakeTextEmbedding
    }

    private func makeSUT(failsToPrepare: Bool = false) throws -> SUT {
        let container = try ModelContainer(
            for: Schema(versionedSchema: SpendLearningSchemaV2.self),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let seedURL = FileManager.default.temporaryDirectory.appending(path: "seed-\(UUID().uuidString).json")
        try Data(seedJSON.utf8).write(to: seedURL)

        let exampleRepository = SwiftDataCategoryExampleRepository(
            modelContext: ModelContext(container),
            userDefaults: UserDefaults(suiteName: "CategorySuggestionUseCaseTests-\(UUID().uuidString)")!,
            seedURL: seedURL
        )
        let categoryRepository = StubCategoryRepositoryForSuggestion(categories: [food, cafe, etc])
        let expenseRepository = StubExpenseRepositoryForSuggestion()
        let embedding = FakeTextEmbedding(vectors: vectors, failsToPrepare: failsToPrepare)

        let useCase = CategorySuggestionUseCase(
            exampleRepository: exampleRepository,
            categoryRepository: categoryRepository,
            expenseRepository: expenseRepository,
            textEmbedding: embedding,
            classifier: KNNCategoryClassifier(k: 3, minimumSimilarity: 0.8)
        )
        return SUT(
            useCase: useCase,
            exampleRepository: exampleRepository,
            categoryRepository: categoryRepository,
            expenseRepository: expenseRepository,
            embedding: embedding
        )
    }

    private func examples(_ sut: SUT, source: CategoryExample.Source? = nil) async throws -> [CategoryExample] {
        try await sut.exampleRepository.fetchExamples(currentModelIdentifier: "fake-model")
            .filter { source == nil || $0.source == source }
    }

    // MARK: - prepare: 시드

    @Test("시드를 카테고리 이름으로 ID에 매핑해 저장하고, 없는 카테고리의 시드는 건너뛴다")
    func prepareSeedsByCategoryName() async throws {
        let sut = try makeSUT()

        await sut.useCase.prepare()

        let seeds = try await examples(sut, source: .seed)
        #expect(Set(seeds.map(\.memo)) == ["김치찌개", "라떼"])
        #expect(seeds.first { $0.memo == "김치찌개" }?.categoryID == food.id)
        #expect(seeds.first { $0.memo == "라떼" }?.vector == [0, 1])
    }

    @Test("prepare를 다시 해도 시드를 다시 적재하지 않는다")
    func prepareDoesNotReseed() async throws {
        let sut = try makeSUT()
        await sut.useCase.prepare()
        let embeddedCount = await sut.embedding.embeddedTexts.count

        await sut.useCase.prepare()

        #expect(try await examples(sut, source: .seed).count == 2)
        #expect(await sut.embedding.embeddedTexts.count == embeddedCount)
    }

    // MARK: - prepare: 기존 지출 가져오기

    @Test("기존 지출을 한 번만 사용자 예시로 가져오고, 같은 메모는 가장 최근 기록만 남긴다")
    func prepareImportsExpenseHistoryOnce() async throws {
        let sut = try makeSUT()
        let older = Date(timeIntervalSince1970: 100)
        let newer = Date(timeIntervalSince1970: 200)
        sut.expenseRepository.expenses = [
            Expense(date: older, category: food, memo: "점심 김치찌개", amount: 9000),
            Expense(date: newer, category: food, memo: " 점심  김치찌개", amount: 9000),
            Expense(date: newer, category: food, memo: "   ", amount: 1000),
            Expense(date: newer, category: food, memo: nil, amount: 1000),
            Expense(date: newer, category: Category(name: "삭제됨", emoji: "❌"), memo: "라떼", amount: 5000),
        ]

        await sut.useCase.prepare()

        let userExamples = try await examples(sut, source: .user)
        #expect(userExamples.count == 1)
        #expect(userExamples.first?.categoryID == food.id)
        #expect(userExamples.first?.updatedAt == newer)
        #expect(userExamples.first?.vector == [0.8, 0.6])
        #expect(sut.exampleRepository.isExpenseHistoryImported)

        sut.expenseRepository.expenses.append(Expense(date: newer, category: cafe, memo: "새 메모", amount: 1))
        await sut.useCase.prepare()

        #expect(try await examples(sut, source: .user).count == 1)
    }

    // MARK: - prepare: 재임베딩 / 정리

    @Test("다른 모델로 만든 예시를 현재 모델로 다시 임베딩한다")
    func prepareReembedsOutdatedExamples() async throws {
        let sut = try makeSUT()
        try await sut.exampleRepository.upsert(
            [CategoryExample(memo: "점심", categoryID: food.id, vector: [0, 0, 1], source: .user)],
            modelIdentifier: "old-model"
        )

        await sut.useCase.prepare()

        #expect(try await sut.exampleRepository.fetchOutdatedExamples(currentModelIdentifier: "fake-model").isEmpty)
        #expect(try await examples(sut, source: .user).first?.vector == [0.96, 0.28])
    }

    @Test("삭제된 카테고리의 예시를 정리한다")
    func prepareRemovesDeletedCategoryExamples() async throws {
        let sut = try makeSUT()
        try await sut.exampleRepository.upsert(
            [CategoryExample(memo: "사료", categoryID: UUID(), vector: [1, 0], source: .user)],
            modelIdentifier: "fake-model"
        )

        await sut.useCase.prepare()

        #expect(try await examples(sut, source: .user).isEmpty)
    }

    @Test("임베딩을 준비하지 못해도 시드는 벡터 없이 카테고리에 연결하고, 지출 가져오기는 미룬다")
    func prepareWithoutEmbedding() async throws {
        let sut = try makeSUT(failsToPrepare: true)
        sut.expenseRepository.expenses = [Expense(date: Date(), category: food, memo: "점심", amount: 1)]
        try await sut.exampleRepository.upsert(
            [CategoryExample(memo: "사료", categoryID: UUID(), vector: [1, 0], source: .user)],
            modelIdentifier: "fake-model"
        )

        await sut.useCase.prepare()

        let seeds = try await examples(sut, source: .seed)
        #expect(Set(seeds.map(\.memo)) == ["김치찌개", "라떼"])
        #expect(seeds.allSatisfy { $0.vector.isEmpty })
        #expect(try await examples(sut, source: .user).isEmpty)
        #expect(sut.exampleRepository.isExpenseHistoryImported == false)
        #expect(await sut.useCase.suggestCategory(for: "김치찌개") == nil)
    }

    @Test("임베딩 실패 후 기본 카테고리 이름을 바꿔도, 다음 prepare에서 시드가 그 카테고리에 벡터와 함께 남는다")
    func seedsSurviveRenameAfterEmbeddingFailure() async throws {
        let sut = try makeSUT(failsToPrepare: true)
        await sut.useCase.prepare()

        // 오프라인 첫 실행 뒤 사용자가 "식비"를 "밥값"으로 변경
        let renamed = Category(id: food.id, name: "밥값", emoji: food.emoji)
        sut.categoryRepository.categories = [renamed, cafe, etc]

        // 다음 실행: 같은 저장소, 다운로드 성공
        let nextLaunch = CategorySuggestionUseCase(
            exampleRepository: sut.exampleRepository,
            categoryRepository: sut.categoryRepository,
            expenseRepository: sut.expenseRepository,
            textEmbedding: FakeTextEmbedding(vectors: vectors),
            classifier: KNNCategoryClassifier(k: 3, minimumSimilarity: 0.8)
        )
        await nextLaunch.prepare()

        let seeds = try await examples(sut, source: .seed)
        #expect(seeds.first { $0.memo == "김치찌개" }?.categoryID == renamed.id)
        #expect(seeds.first { $0.memo == "김치찌개" }?.vector == [1, 0])
        #expect(await nextLaunch.suggestCategory(for: "점심")?.name == "밥값")
    }

    // MARK: - suggest

    @Test("메모와 의미가 가까운 예시의 카테고리를 추천한다")
    func suggestUsesNearestNeighbors() async throws {
        let sut = try makeSUT()
        await sut.useCase.prepare()

        #expect(await sut.useCase.suggestCategory(for: "점심")?.id == food.id)
    }

    @Test("가까운 예시가 없으면 추천하지 않는다")
    func suggestReturnsNilWhenNothingIsClose() async throws {
        let sut = try makeSUT()
        await sut.useCase.prepare()

        #expect(await sut.useCase.suggestCategory(for: "택시") == nil)
        #expect(await sut.useCase.suggestCategory(for: "  ") == nil)
    }

    @Test("임베딩이 준비되지 않았으면 학습한 메모의 완전 일치만 추천한다")
    func suggestWithoutEmbeddingUsesExactMatch() async throws {
        let sut = try makeSUT()

        await sut.useCase.learn(memo: "스타벅스", category: cafe)

        #expect(await sut.useCase.suggestCategory(for: "스타벅스")?.id == cafe.id)
        #expect(await sut.useCase.suggestCategory(for: "라떼") == nil)
    }

    @Test("삭제된 카테고리의 예시는 정리 전이라도 추천에 쓰지 않는다")
    func suggestIgnoresDeletedCategories() async throws {
        let sut = try makeSUT()
        let pet = Category(name: "반려동물", emoji: "🐶")
        sut.categoryRepository.categories.append(pet)
        await sut.useCase.learn(memo: "사료", category: pet)

        sut.categoryRepository.categories.removeAll { $0.id == pet.id }

        #expect(await sut.useCase.suggestCategory(for: "사료") == nil)
    }

    // MARK: - learn

    @Test("학습한 메모는 시드보다 우선해 추천된다")
    func learnedExampleOverridesSeed() async throws {
        let sut = try makeSUT()
        await sut.useCase.prepare()

        await sut.useCase.learn(memo: "라떼", category: food)

        #expect(await sut.useCase.suggestCategory(for: "라떼")?.id == food.id)
    }

    @Test("임베딩 준비 전에 학습한 예시는 다음 prepare에서 벡터가 채워진다")
    func learnBeforeEmbeddingIsReembedded() async throws {
        let sut = try makeSUT()
        await sut.useCase.learn(memo: "점심", category: food)
        #expect(try await examples(sut, source: .user).first?.vector == [])

        await sut.useCase.prepare()

        #expect(try await examples(sut, source: .user).first?.vector == [0.96, 0.28])
    }

    // MARK: - reset

    @Test("학습 초기화는 사용자 예시만 지우고 시드는 남긴다")
    func resetLearningKeepsSeeds() async throws {
        let sut = try makeSUT()
        await sut.useCase.prepare()
        await sut.useCase.learn(memo: "점심", category: food)

        try await sut.useCase.resetLearning()

        #expect(try await examples(sut, source: .user).isEmpty)
        #expect(try await examples(sut, source: .seed).count == 2)
    }
}
