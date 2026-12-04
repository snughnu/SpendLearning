//
//  NewExpenseViewModel.swift
//  SpendLearning
//
//  Created by 김성훈 on 7/2/26.
//

import Foundation
import Combine

@MainActor
final class NewExpenseViewModel {

    // MARK: - Output
    @Published private(set) var selectedCategory: Category?
    @Published private(set) var categories: [Category] = []
    @Published private(set) var fetchError: Error? = nil

    var initialAmount: Int { amount }
    var initialMemo: String { memo }

    // MARK: - Private
    private let expenseUseCase: ExpenseUseCaseProtocol
    private let categoryUseCase: CategoryUseCaseProtocol
    private let categorySuggestionUseCase: CategorySuggestionUseCaseProtocol
    private let date: Date
    private var amount: Int = 0
    private var memo: String = ""
    private let editingExpense: Expense?
    /// 추천할 근거가 없을 때 되돌아갈, 화면을 처음 열었을 때의 카테고리
    private let prefillCategory: Category?

    /// 사용자가 카테고리를 직접 고른 뒤에는 메모 기반 추천으로 덮어쓰지 않는다.
    private var isCategoryManuallySelected: Bool
    private let memoSubject = PassthroughSubject<String, Never>()
    private var cancellables = Set<AnyCancellable>()
    /// 메모가 바뀌면 이전 메모의 추천 결과가 늦게 도착해도 반영하지 않도록 취소한다.
    private var suggestionTask: Task<Void, Never>?

    // MARK: - Init
    init(
        expenseUseCase: ExpenseUseCaseProtocol,
        categoryUseCase: CategoryUseCaseProtocol,
        categorySuggestionUseCase: CategorySuggestionUseCaseProtocol,
        date: Date,
        editingExpense: Expense? = nil,
        prefillCategory: Category? = nil,
        suggestionDebounce: DispatchQueue.SchedulerTimeType.Stride = .milliseconds(300)
    ) {
        self.expenseUseCase = expenseUseCase
        self.categoryUseCase = categoryUseCase
        self.categorySuggestionUseCase = categorySuggestionUseCase
        self.date = date
        self.editingExpense = editingExpense
        self.prefillCategory = prefillCategory

        if let expense = editingExpense {
            self.amount = expense.amount
            self.memo = expense.memo ?? ""
            self.selectedCategory = expense.category
            self.isCategoryManuallySelected = true
        } else {
            self.selectedCategory = prefillCategory
            self.isCategoryManuallySelected = false
        }

        bindCategorySuggestion(debounce: suggestionDebounce)
    }

    // MARK: - Input
    func loadCategories() async {
        do {
            categories = try await categoryUseCase.fetchCategories()
            fetchError = nil
        } catch {
            fetchError = error
        }
    }

    func didSelectCategory(_ category: Category) {
        isCategoryManuallySelected = true
        suggestionTask?.cancel()
        selectedCategory = category
    }

    func didInputAmount(_ amount: Int) {
        self.amount = amount
    }

    func didInputMemo(_ memo: String) {
        self.memo = memo
        memoSubject.send(memo)
    }

    func didSaveExpense() async {
        guard let category = selectedCategory else { return }
        if let editing = editingExpense {
            await expenseUseCase.delete(editing)
        }
        let expense = Expense(
            date: date,
            category: category,
            memo: memo.isEmpty ? nil : memo,
            amount: amount
        )
        await expenseUseCase.add(expense)
        learnConfirmedCategory(category)
    }
}

// MARK: - Category Suggestion
private extension NewExpenseViewModel {

    func bindCategorySuggestion(debounce: DispatchQueue.SchedulerTimeType.Stride) {
        memoSubject
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .removeDuplicates()
            .debounce(for: debounce, scheduler: DispatchQueue.main)
            .sink { [weak self] memo in
                self?.suggestCategory(for: memo)
            }
            .store(in: &cancellables)
    }

    func suggestCategory(for memo: String) {
        suggestionTask?.cancel()
        guard !isCategoryManuallySelected else { return }
        guard !memo.isEmpty else {
            applySuggestion(nil)
            return
        }

        let useCase = categorySuggestionUseCase
        suggestionTask = Task { [weak self] in
            let suggested = await useCase.suggestCategory(for: memo)
            guard !Task.isCancelled else { return }
            self?.applySuggestion(suggested)
        }
    }

    /// 추천이 없으면(메모를 지웠거나 근거 부족) 이전 추천을 남기지 않고 처음 카테고리로 되돌린다.
    func applySuggestion(_ suggested: Category?) {
        guard !isCategoryManuallySelected,
              let next = suggested ?? prefillCategory,
              next.id != selectedCategory?.id else { return }
        selectedCategory = next
    }

    /// 사용자가 확인하고 저장한 (메모, 카테고리)만 학습에 반영
    func learnConfirmedCategory(_ category: Category) {
        let memo = memo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !memo.isEmpty else { return }
        let useCase = categorySuggestionUseCase
        Task {
            await useCase.learn(memo: memo, category: category)
        }
    }
}
