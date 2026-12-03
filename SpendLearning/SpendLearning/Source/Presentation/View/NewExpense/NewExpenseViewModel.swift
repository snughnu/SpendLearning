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
    private let categoryPredictor: CategoryPredictor
    private let date: Date
    private var amount: Int = 0
    private var memo: String = ""
    private let editingExpense: Expense?

    /// 사용자가 카테고리를 직접 고른 뒤에는 메모 기반 추천으로 덮어쓰지 않는다.
    private var isCategoryManuallySelected: Bool
    private let memoSubject = PassthroughSubject<String, Never>()
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Init
    init(
        expenseUseCase: ExpenseUseCaseProtocol,
        categoryUseCase: CategoryUseCaseProtocol,
        categoryPredictor: CategoryPredictor,
        date: Date,
        editingExpense: Expense? = nil,
        prefillCategory: Category? = nil,
        suggestionDebounce: DispatchQueue.SchedulerTimeType.Stride = .milliseconds(300)
    ) {
        self.expenseUseCase = expenseUseCase
        self.categoryUseCase = categoryUseCase
        self.categoryPredictor = categoryPredictor
        self.date = date
        self.editingExpense = editingExpense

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
        guard !isCategoryManuallySelected, !memo.isEmpty, !categories.isEmpty else { return }

        let prediction = categoryPredictor.predict(memo: memo)
        // 예측 라벨과 같은 이름의 카테고리가 없으면 기본 카테고리로 폴백
        let suggested = categories.first { $0.name == prediction.category }
            ?? categories.first { !$0.isDeletable }

        guard let suggested, suggested.id != selectedCategory?.id else { return }
        selectedCategory = suggested
    }

    /// 사용자가 확인하고 저장한 (메모, 카테고리)만 학습에 반영
    func learnConfirmedCategory(_ category: Category) {
        let memo = memo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !memo.isEmpty else { return }
        let predictor = categoryPredictor
        Task {
            try? await predictor.update(memo: memo, confirmedCategory: category.name)
        }
    }
}
