//
//  HomeViewModelTests.swift
//  SpendLearning
//
//  Created by 김성훈 on 7/1/26.
//

import Testing

final class StubExpenseUseCase: ExpenseUseCaseProtocol {
    func add(_ expense: Expense) async {}
    func fetch(year: Int, month: Int) async -> [Expense] { [] }
    func delete(_ expense: Expense) async {}
    func deleteAll() async {}
}

@Suite("HomeViewModel")
@MainActor
struct HomeViewModelTests {

    private func makeSUT(categoryUseCase: StubCategoryUseCase = StubCategoryUseCase()) -> HomeViewModel {
        HomeViewModel(expenseUseCase: StubExpenseUseCase(), categoryUseCase: categoryUseCase)
    }

    @Test("1월에서 이전 달로 가면 전년도 12월이 된다")
    func previousMonthFromJanuary() async {
        let sut = makeSUT()
        sut.didSelectYearMonth(year: 2026, month: 1)

        sut.didTapPreviousMonth()

        #expect(sut.currentYear == 2025)
        #expect(sut.currentMonth == 12)
    }

    @Test("12월에서 다음 달로 가면 다음년도 1월이 된다")
    func nextMonthFromDecember() async {
        let sut = makeSUT()
        sut.didSelectYearMonth(year: 2026, month: 12)

        sut.didTapNextMonth()

        #expect(sut.currentYear == 2027)
        #expect(sut.currentMonth == 1)
    }

    @Test("기본 카테고리는 삭제할 수 없는 카테고리다")
    func fetchDefaultCategoryReturnsUndeletable() async {
        let stub = StubCategoryUseCase()
        let etc = Category(name: "기타", emoji: "📦", isDeletable: false)
        stub.stubbedCategories = [Category(name: "식비", emoji: "🍚"), etc]
        let sut = makeSUT(categoryUseCase: stub)

        #expect(await sut.fetchDefaultCategory()?.id == etc.id)
    }

    @Test("카테고리를 불러오지 못하면 기본 카테고리는 nil이다")
    func fetchDefaultCategoryReturnsNilOnFailure() async {
        let stub = StubCategoryUseCase()
        stub.shouldThrow = true
        let sut = makeSUT(categoryUseCase: stub)

        #expect(await sut.fetchDefaultCategory() == nil)
    }
}
