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

@Suite("NewExpenseViewModel")
@MainActor
struct NewExpenseViewModelTests {

    @Test("추가 모드에서 저장 시 add만 호출된다")
    func saveInAddMode() async {
        let spy = SpyExpenseUseCase()
        let sut = NewExpenseViewModel(
            expenseUseCase: spy,
            categoryUseCase: StubCategoryUseCaseForNewExpense(),
            categoryPredictor: CategoryPredictor(),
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
            categoryPredictor: CategoryPredictor(),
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
            categoryPredictor: CategoryPredictor(),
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
            categoryPredictor: CategoryPredictor(),
            date: Date()
        )

        await sut.loadCategories()

        #expect(sut.fetchError != nil)
    }

    // MARK: - 카테고리 추천

    // 테스트 타깃은 호스트 앱 없이 실행돼 번들에 모델이 없으므로 CategoryPredictor는 항상 "기타"를 반환한다.
    // 모델이 로드되더라도 categories에 [식비, 기타]만 두면 "스타벅스" 추천은 기타로 폴백되므로 결과가 같다.
    private let food = Category(name: "식비", emoji: "🍚")
    private let etc = Category(name: "기타", emoji: "📦", isDeletable: false)

    private func makeSuggestionSUT(editingExpense: Expense? = nil) async -> NewExpenseViewModel {
        let stub = StubCategoryUseCaseForNewExpense()
        stub.stubbedCategories = [food, etc]
        let sut = NewExpenseViewModel(
            expenseUseCase: SpyExpenseUseCase(),
            categoryUseCase: stub,
            categoryPredictor: CategoryPredictor(),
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

    @Test("메모 입력 후 디바운스가 지나면 추천 카테고리로 바뀐다")
    func memoInputSuggestsCategory() async {
        let sut = await makeSuggestionSUT()

        sut.didInputMemo("스타벅스")
        await waitForDebounce()

        #expect(sut.selectedCategory?.id == etc.id)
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
