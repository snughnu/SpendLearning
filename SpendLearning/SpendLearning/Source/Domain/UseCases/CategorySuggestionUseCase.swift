//
//  CategorySuggestionUseCase.swift
//  SpendLearning
//
//  Created by 김성훈 on 12/4/26.
//

import Foundation

final class CategorySuggestionUseCase: CategorySuggestionUseCaseProtocol {

    private let exampleRepository: CategoryExampleRepositoryProtocol
    private let categoryRepository: CategoryRepositoryProtocol
    private let expenseRepository: ExpenseRepositoryProtocol
    private let textEmbedding: TextEmbeddingProtocol
    private let classifier: KNNCategoryClassifier

    init(
        exampleRepository: CategoryExampleRepositoryProtocol,
        categoryRepository: CategoryRepositoryProtocol,
        expenseRepository: ExpenseRepositoryProtocol,
        textEmbedding: TextEmbeddingProtocol,
        classifier: KNNCategoryClassifier = KNNCategoryClassifier()
    ) {
        self.exampleRepository = exampleRepository
        self.categoryRepository = categoryRepository
        self.expenseRepository = expenseRepository
        self.textEmbedding = textEmbedding
        self.classifier = classifier
    }

    // MARK: - Prepare

    func prepare() async {
        guard let categories = try? await categoryRepository.fetchCategories(), !categories.isEmpty else { return }

        // 카테고리 삭제/초기화는 CategoryUseCase가 하므로, 남은 예시는 여기서 정리한다.
        try? await exampleRepository.deleteExamples(notIn: Set(categories.map(\.id)))

        // 임베딩을 쓸 수 없으면(미지원, 다운로드 실패) 완전 일치만으로 추천하고 다음 실행 때 다시 시도한다.
        guard (try? await textEmbedding.prepare()) != nil,
              let modelIdentifier = await textEmbedding.modelIdentifier else { return }

        await reembedOutdatedExamples(modelIdentifier: modelIdentifier)
        await seedExamplesIfNeeded(categories: categories, modelIdentifier: modelIdentifier)
        await importExpenseHistoryIfNeeded(categories: categories, modelIdentifier: modelIdentifier)
    }

    // MARK: - Suggest

    func suggestCategory(for memo: String) async -> Category? {
        guard !CategoryExample.normalize(memo).isEmpty,
              let categories = try? await categoryRepository.fetchCategories() else { return nil }

        let modelIdentifier = await readyModelIdentifier()
        let vector: [Float]? = modelIdentifier == nil ? nil : try? await textEmbedding.embed(memo)
        let examples = (try? await exampleRepository.fetchExamples(currentModelIdentifier: modelIdentifier)) ?? []

        // 아직 정리되지 않은 삭제된 카테고리의 예시는 무시한다.
        let categoryIDs = Set(categories.map(\.id))
        let candidates = examples.filter { categoryIDs.contains($0.categoryID) }

        guard let categoryID = classifier.classify(memo: memo, vector: vector, examples: candidates) else { return nil }
        return categories.first { $0.id == categoryID }
    }

    // MARK: - Learn

    func learn(memo: String, category: Category) async {
        guard !CategoryExample.normalize(memo).isEmpty else { return }

        // 임베딩이 준비되지 않았어도 완전 일치용으로 저장해 두고, 벡터는 다음 prepare에서 채운다.
        let modelIdentifier = await readyModelIdentifier()
        let vector: [Float] = modelIdentifier == nil ? [] : ((try? await textEmbedding.embed(memo)) ?? [])
        let example = CategoryExample(memo: memo, categoryID: category.id, vector: vector, source: .user)

        try? await exampleRepository.upsert(
            [example],
            modelIdentifier: vector.isEmpty ? Self.missingVectorModelIdentifier : (modelIdentifier ?? "")
        )
    }

    // MARK: - Reset

    func resetLearning() async throws {
        try await exampleRepository.deleteUserExamples()
    }
}

// MARK: - Prepare Steps

private extension CategorySuggestionUseCase {

    /// 벡터 없이 저장된 예시에 붙이는 식별자. 어떤 모델과도 달라 다음 prepare에서 다시 임베딩된다.
    static let missingVectorModelIdentifier = ""

    func readyModelIdentifier() async -> String? {
        guard await textEmbedding.isReady else { return nil }
        return await textEmbedding.modelIdentifier
    }

    /// iOS 업데이트로 임베딩 모델이 바뀌었거나 벡터 없이 저장된 예시를 메모 원문으로 다시 임베딩한다.
    func reembedOutdatedExamples(modelIdentifier: String) async {
        guard let outdated = try? await exampleRepository.fetchOutdatedExamples(currentModelIdentifier: modelIdentifier),
              !outdated.isEmpty else { return }

        var vectors: [UUID: [Float]] = [:]
        for example in outdated {
            vectors[example.id] = try? await textEmbedding.embed(example.memo)
        }
        try? await exampleRepository.updateVectors(vectors, modelIdentifier: modelIdentifier)
    }

    /// 번들 시드를 기본 카테고리 이름으로 ID에 매핑해 저장한다. 이름이 바뀌었거나 삭제된 카테고리의 시드는 건너뛴다.
    func seedExamplesIfNeeded(categories: [Category], modelIdentifier: String) async {
        guard (try? await exampleRepository.hasSeedExamples()) == false,
              let entries = try? exampleRepository.loadSeedEntries() else { return }

        let categoryIDByName = Dictionary(categories.map { ($0.name, $0.id) }, uniquingKeysWith: { first, _ in first })
        var examples: [CategoryExample] = []
        for entry in entries {
            guard let categoryID = categoryIDByName[entry.categoryName],
                  let vector = try? await textEmbedding.embed(entry.memo) else { continue }
            examples.append(CategoryExample(memo: entry.memo, categoryID: categoryID, vector: vector, source: .seed))
        }
        try? await exampleRepository.upsert(examples, modelIdentifier: modelIdentifier)
    }

    /// 업데이트 직후 한 번, 이미 기록된 지출(메모 + 카테고리)을 사용자 예시로 가져온다.
    /// 자모 벡터로 학습된 이전 Core ML 모델의 학습분은 옮길 수 없어 이것으로 대신한다.
    func importExpenseHistoryIfNeeded(categories: [Category], modelIdentifier: String) async {
        guard !exampleRepository.isExpenseHistoryImported else { return }

        let categoryIDs = Set(categories.map(\.id))
        // 같은 메모를 여러 번 기록했으면 가장 최근 기록 하나만 남긴다.
        var latestByKey: [ExampleKey: Expense] = [:]
        for expense in await expenseRepository.fetchAllExpenses() {
            guard let memo = expense.memo, categoryIDs.contains(expense.category.id) else { continue }
            let normalizedMemo = CategoryExample.normalize(memo)
            guard !normalizedMemo.isEmpty else { continue }

            let key = ExampleKey(normalizedMemo: normalizedMemo, categoryID: expense.category.id)
            if let existing = latestByKey[key], existing.date >= expense.date { continue }
            latestByKey[key] = expense
        }

        // 같은 메모는 카테고리가 달라도 벡터가 같으므로 한 번만 임베딩한다.
        var vectorByMemo: [String: [Float]] = [:]
        var examples: [CategoryExample] = []
        for (key, expense) in latestByKey {
            if vectorByMemo[key.normalizedMemo] == nil {
                vectorByMemo[key.normalizedMemo] = try? await textEmbedding.embed(expense.memo ?? "")
            }
            guard let vector = vectorByMemo[key.normalizedMemo] else { continue }
            examples.append(CategoryExample(
                memo: expense.memo ?? "",
                categoryID: key.categoryID,
                vector: vector,
                source: .user,
                updatedAt: expense.date
            ))
        }

        do {
            try await exampleRepository.upsert(examples, modelIdentifier: modelIdentifier)
            exampleRepository.markExpenseHistoryImported()
        } catch {
            // 저장에 실패하면 다음 prepare에서 다시 가져온다.
        }
    }

    struct ExampleKey: Hashable {
        let normalizedMemo: String
        let categoryID: UUID
    }
}
