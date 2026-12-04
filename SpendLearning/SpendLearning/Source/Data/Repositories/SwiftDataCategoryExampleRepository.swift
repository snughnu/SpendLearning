//
//  SwiftDataCategoryExampleRepository.swift
//  SpendLearning
//
//  Created by 김성훈 on 12/4/26.
//

import Foundation
import SwiftData

final class SwiftDataCategoryExampleRepository: CategoryExampleRepositoryProtocol {

    private enum Key {
        static let expenseHistoryImported = "categoryExample.expenseHistoryImported"
    }

    private let modelContext: ModelContext
    private let userDefaults: UserDefaults
    private let seedURL: URL?

    init(
        modelContext: ModelContext,
        userDefaults: UserDefaults = .standard,
        seedURL: URL? = Bundle.main.url(forResource: "category_seed", withExtension: "json")
    ) {
        self.modelContext = modelContext
        self.userDefaults = userDefaults
        self.seedURL = seedURL
    }

    func fetchExamples(currentModelIdentifier: String?) async throws -> [CategoryExample] {
        try modelContext.fetch(FetchDescriptor<CategoryExampleModel>()).map { model in
            let isComparable = model.modelIdentifier == currentModelIdentifier
            return toExample(model, vector: isComparable ? Self.decode(model.vectorData) : [])
        }
    }

    func fetchOutdatedExamples(currentModelIdentifier: String) async throws -> [CategoryExample] {
        let predicate = #Predicate<CategoryExampleModel> { $0.modelIdentifier != currentModelIdentifier }
        return try modelContext.fetch(FetchDescriptor(predicate: predicate)).map {
            toExample($0, vector: [])
        }
    }

    func hasSeedExamples() async throws -> Bool {
        var descriptor = FetchDescriptor<CategoryExampleModel>(predicate: #Predicate { $0.isSeed })
        descriptor.fetchLimit = 1
        return try !modelContext.fetch(descriptor).isEmpty
    }

    func upsert(_ examples: [CategoryExample], modelIdentifier: String) async throws {
        guard !examples.isEmpty else { return }

        // 예시마다 조회하지 않도록 기존 예시를 한 번에 읽어 키로 찾는다.
        let existing = try modelContext.fetch(FetchDescriptor<CategoryExampleModel>())
        var modelByKey = Dictionary(
            existing.map { (UpsertKey($0), $0) },
            uniquingKeysWith: { first, _ in first }
        )

        for example in examples {
            let key = UpsertKey(example)
            if let model = modelByKey[key] {
                model.memo = example.memo
                model.vectorData = Self.encode(example.vector)
                model.modelIdentifier = modelIdentifier
                model.updatedAt = max(model.updatedAt, example.updatedAt)
            } else {
                let model = toModel(example, modelIdentifier: modelIdentifier)
                modelContext.insert(model)
                modelByKey[key] = model
            }
        }
        try modelContext.save()
    }

    func updateVectors(_ vectors: [UUID: [Float]], modelIdentifier: String) async throws {
        guard !vectors.isEmpty else { return }
        let models = try modelContext.fetch(FetchDescriptor<CategoryExampleModel>())
        for model in models {
            guard let vector = vectors[model.id] else { continue }
            model.vectorData = Self.encode(vector)
            model.modelIdentifier = modelIdentifier
        }
        try modelContext.save()
    }

    func deleteExamples(notIn categoryIDs: Set<UUID>) async throws {
        let models = try modelContext.fetch(FetchDescriptor<CategoryExampleModel>())
        models
            .filter { !categoryIDs.contains($0.categoryID) }
            .forEach { modelContext.delete($0) }
        try modelContext.save()
    }

    func deleteUserExamples() async throws {
        let predicate = #Predicate<CategoryExampleModel> { !$0.isSeed }
        try modelContext.fetch(FetchDescriptor(predicate: predicate)).forEach { modelContext.delete($0) }
        try modelContext.save()
    }

    func loadSeedEntries() throws -> [CategorySeedEntry] {
        guard let seedURL else { throw CategoryExampleRepositoryError.seedFileNotFound }
        let data = try Data(contentsOf: seedURL)
        return try JSONDecoder().decode([SeedDTO].self, from: data).map {
            CategorySeedEntry(memo: $0.memo, categoryName: $0.category)
        }
    }

    var isExpenseHistoryImported: Bool {
        userDefaults.bool(forKey: Key.expenseHistoryImported)
    }

    func markExpenseHistoryImported() {
        userDefaults.set(true, forKey: Key.expenseHistoryImported)
    }
}

// MARK: - Upsert Key

private extension SwiftDataCategoryExampleRepository {

    /// 같은 메모라도 시드와 사용자 예시는 따로 둔다. (학습 초기화 시 사용자 예시만 지울 수 있도록)
    struct UpsertKey: Hashable {
        let normalizedMemo: String
        let categoryID: UUID
        let isSeed: Bool

        init(_ model: CategoryExampleModel) {
            normalizedMemo = model.normalizedMemo
            categoryID = model.categoryID
            isSeed = model.isSeed
        }

        init(_ example: CategoryExample) {
            normalizedMemo = example.normalizedMemo
            categoryID = example.categoryID
            isSeed = example.source == .seed
        }
    }

    struct SeedDTO: Decodable {
        let memo: String
        let category: String
    }
}

// MARK: - Mapping

private extension SwiftDataCategoryExampleRepository {

    func toExample(_ model: CategoryExampleModel, vector: [Float]) -> CategoryExample {
        CategoryExample(
            id: model.id,
            memo: model.memo,
            categoryID: model.categoryID,
            vector: vector,
            source: model.isSeed ? .seed : .user,
            updatedAt: model.updatedAt
        )
    }

    func toModel(_ example: CategoryExample, modelIdentifier: String) -> CategoryExampleModel {
        CategoryExampleModel(
            id: example.id,
            memo: example.memo,
            normalizedMemo: example.normalizedMemo,
            categoryID: example.categoryID,
            vectorData: Self.encode(example.vector),
            modelIdentifier: modelIdentifier,
            isSeed: example.source == .seed,
            updatedAt: example.updatedAt
        )
    }

    static func encode(_ vector: [Float]) -> Data {
        vector.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    /// Data의 바이트 정렬을 보장할 수 없으므로 정렬된 배열로 복사해서 읽는다.
    static func decode(_ data: Data) -> [Float] {
        var vector = [Float](repeating: 0, count: data.count / MemoryLayout<Float>.stride)
        _ = vector.withUnsafeMutableBytes { data.copyBytes(to: $0) }
        return vector
    }
}

enum CategoryExampleRepositoryError: Error {
    case seedFileNotFound
}
