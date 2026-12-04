//
//  NewExpenseViewModelTests.swift
//  SpendLearning
//
//  Created by 김성훈 on 7/2/26.
//

import Testing
import Foundation

final class SpyExpenseUseCase: ExpenseUseCaseProtocol {
    private(set) var addCallCount = 0
    private(set) var addedExpense: Expense?
    private(set) var deleteCallCount = 0
    private(set) var deletedExpense: Expense?

    func fetch(year: Int, month: Int) async -> [Expense] { [] }
    func add(_ expense: Expense) async { addCallCount += 1; addedExpense = expense }
    func delete(_ expense: Expense) async { deleteCallCount += 1; deletedExpense = expense }
    func deleteAll() async {}
}

final class StubCategoryUseCaseForNewExpense: CategoryUseCaseProtocol {
    var stubbedCategories: [Category] = []
    var shouldThrow = false

    func fetchCategories() async throws -> [Category] {
        if shouldThrow { throw StubError.generic }
        return stubbedCategories
    }

    func addCategory(name: String, emoji: String) async throws {}
    func updateCategory(_ category: Category, name: String, emoji: String) async throws {}
    func deleteCategory(_ category: Category) async throws {}
    func resetToDefault() async throws {}
    func reorderCategories(_ categories: [Category]) async throws {}
}

final class StubCategorySuggestionUseCase: CategorySuggestionUseCaseProtocol {
    /// 메모별 추천 결과. 없는 메모는 nil(추천 없음).
    var suggestions: [String: Category] = [:]
    private(set) var learned: [(memo: String, category: Category)] = []
    private(set) var resetLearningCallCount = 0

    func prepare() async {}

    func suggestCategory(for memo: String) async -> Category? { suggestions[memo] }

    func learn(memo: String, category: Category) async {
        learned.append((memo, category))
    }

    func resetLearning() async throws {
        resetLearningCallCount += 1
    }
}

@Suite("NewExpenseViewModel")
@MainActor
struct NewExpenseViewModelTests {

    @Test("추가 모드에서 저장 시 add만 호출된다")
    func saveInAddMode() async {
        let spy = SpyExpenseUseCase()
        let sut = NewExpenseViewModel(
            expenseUseCase: spy,
            categoryUseCase: StubCategoryUseCaseForNewExpense(),
            categorySuggestionUseCase: StubCategorySuggestionUseCase(),
            date: Date()
        )
        sut.didSelectCategory(Category(name: "식비", emoji: "🍚"))

        await sut.didSaveExpense()

        #expect(spy.addCallCount == 1)
        #expect(spy.deleteCallCount == 0)
    }

    @Test("수정 모드에서 저장 시 delete 후 add가 호출된다")
    func saveInEditMode() async {
        let spy = SpyExpenseUseCase()
        let food = Category(name: "식비", emoji: "🍚")
        let editing = Expense(date: Date(), category: food, memo: nil, amount: 5000)
        let sut = NewExpenseViewModel(
            expenseUseCase: spy,
            categoryUseCase: StubCategoryUseCaseForNewExpense(),
            categorySuggestionUseCase: StubCategorySuggestionUseCase(),
            date: Date(),
            editingExpense: editing
        )
        sut.didSelectCategory(Category(name: "카페", emoji: "☕️"))

        await sut.didSaveExpense()

        #expect(spy.deleteCallCount == 1)
        #expect(spy.deletedExpense?.id == editing.id)
        #expect(spy.addCallCount == 1)
    }

    @Test("수정 모드에서 initialAmount와 initialMemo가 기존 값으로 반환된다")
    func initialValuesInEditMode() {
        let food = Category(name: "식비", emoji: "🍚")
        let editing = Expense(date: Date(), category: food, memo: "점심", amount: 12000)
        let sut = NewExpenseViewModel(
            expenseUseCase: SpyExpenseUseCase(),
            categoryUseCase: StubCategoryUseCaseForNewExpense(),
            categorySuggestionUseCase: StubCategorySuggestionUseCase(),
            date: Date(),
            editingExpense: editing
        )

        #expect(sut.initialAmount == 12000)
        #expect(sut.initialMemo == "점심")
    }

    @Test("fetchCategories 실패 시 fetchError가 설정된다")
    func loadCategoriesSetsErrorOnFailure() async {
        let stub = StubCategoryUseCaseForNewExpense()
        stub.shouldThrow = true
        let sut = NewExpenseViewModel(
            expenseUseCase: SpyExpenseUseCase(),
            categoryUseCase: stub,
            categorySuggestionUseCase: StubCategorySuggestionUseCase(),
            date: Date()
        )

        await sut.loadCategories()

        #expect(sut.fetchError != nil)
    }

    // MARK: - 카테고리 추천

    private let food = Category(name: "식비", emoji: "🍚")
    private let cafe = Category(name: "카페/간식", emoji: "☕️")
    private let etc = Category(name: "기타", emoji: "📦", isDeletable: false)

    private func makeSuggestionSUT(
        editingExpense: Expense? = nil,
        suggestion: StubCategorySuggestionUseCase = StubCategorySuggestionUseCase()
    ) async -> NewExpenseViewModel {
        let stub = StubCategoryUseCaseForNewExpense()
        stub.stubbedCategories = [food, cafe, etc]
        suggestion.suggestions["스타벅스"] = cafe
        let sut = NewExpenseViewModel(
            expenseUseCase: SpyExpenseUseCase(),
            categoryUseCase: stub,
            categorySuggestionUseCase: suggestion,
            date: Date(),
            editingExpense: editingExpense,
            prefillCategory: food,
            suggestionDebounce: .milliseconds(10)
        )
        await sut.loadCategories()
        return sut
    }

    private func waitForDebounce() async {
        try? await Task.sleep(for: .milliseconds(100))
    }

    /// 다른 테스트와 병렬로 돌 때 메인 액터가 바쁠 수 있어, 고정 대기 대신 조건을 만족할 때까지(최대 2초) 기다린다.
    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<100 where !condition() {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test("메모 입력 후 디바운스가 지나면 추천 카테고리로 바뀐다")
    func memoInputSuggestsCategory() async {
        let sut = await makeSuggestionSUT()

        sut.didInputMemo("스타벅스")
        await waitUntil { sut.selectedCategory?.id == cafe.id }

        #expect(sut.selectedCategory?.id == cafe.id)
    }

    @Test("추천이 없는 메모로 바꾸면 처음 카테고리로 되돌린다")
    func noSuggestionRevertsToPrefill() async {
        let sut = await makeSuggestionSUT()
        sut.didInputMemo("스타벅스")
        await waitUntil { sut.selectedCategory?.id == cafe.id }
        #expect(sut.selectedCategory?.id == cafe.id)

        sut.didInputMemo("알 수 없는 메모")
        await waitUntil { sut.selectedCategory?.id == food.id }

        #expect(sut.selectedCategory?.id == food.id)
    }

    @Test("메모를 지우면 처음 카테고리로 되돌린다")
    func clearingMemoRevertsToPrefill() async {
        let sut = await makeSuggestionSUT()
        sut.didInputMemo("스타벅스")
        await waitForDebounce()

        sut.didInputMemo("")
        await waitForDebounce()

        #expect(sut.selectedCategory?.id == food.id)
    }

    @Test("메모를 입력하고 저장하면 확정한 카테고리로 학습한다")
    func saveLearnsConfirmedCategory() async {
        let suggestion = StubCategorySuggestionUseCase()
        let sut = await makeSuggestionSUT(suggestion: suggestion)
        sut.didInputMemo(" 스타벅스 ")
        sut.didSelectCategory(food)

        await sut.didSaveExpense()
        await waitForDebounce()

        #expect(suggestion.learned.map(\.memo) == ["스타벅스"])
        #expect(suggestion.learned.first?.category.id == food.id)
    }

    @Test("메모 없이 저장하면 학습하지 않는다")
    func saveWithoutMemoDoesNotLearn() async {
        let suggestion = StubCategorySuggestionUseCase()
        let sut = await makeSuggestionSUT(suggestion: suggestion)

        await sut.didSaveExpense()
        await waitForDebounce()

        #expect(suggestion.learned.isEmpty)
    }

    @Test("카테고리를 직접 고른 뒤에는 메모를 입력해도 추천으로 덮어쓰지 않는다")
    func manualSelectionIsNotOverridden() async {
        let sut = await makeSuggestionSUT()
        sut.didSelectCategory(food)

        sut.didInputMemo("스타벅스")
        await waitForDebounce()

        #expect(sut.selectedCategory?.id == food.id)
    }

    @Test("수정 모드에서는 메모를 바꿔도 기존 카테고리를 유지한다")
    func editModeKeepsOriginalCategory() async {
        let editing = Expense(date: Date(), category: food, memo: "점심", amount: 9000)
        let sut = await makeSuggestionSUT(editingExpense: editing)

        sut.didInputMemo("스타벅스")
        await waitForDebounce()

        #expect(sut.selectedCategory?.id == food.id)
    }

    @Test("공백뿐인 메모는 추천하지 않는다")
    func blankMemoDoesNotSuggest() async {
        let sut = await makeSuggestionSUT()

        sut.didInputMemo("   ")
        await waitForDebounce()

        #expect(sut.selectedCategory?.id == food.id)
    }
}
