//
//  HomeViewModel.swift
//  SpendLearning
//
//  Created by 김성훈 on 7/1/26.
//

import Foundation
import Combine

@MainActor
final class HomeViewModel {

    // MARK: - Output
    @Published private(set) var currentYear: Int
    @Published private(set) var currentMonth: Int
    @Published private(set) var selectedDate: Date
    @Published private(set) var calendarDays: [CalendarDay] = []
    @Published private(set) var selectedDayExpenses: [Expense] = []
    @Published private(set) var selectedDayTotal: Int = 0
    @Published private(set) var totalAmount: Int = 0
    @Published private(set) var calendarWeekCount: Int = 6

    let expenseUseCase: ExpenseUseCaseProtocol
    private let categoryUseCase: CategoryUseCaseProtocol

    // MARK: - Init
    init(expenseUseCase: ExpenseUseCaseProtocol, categoryUseCase: CategoryUseCaseProtocol) {
        let now = Date()
        let calendar = Calendar.current
        self.currentYear = calendar.component(.year, from: now)
        self.currentMonth = calendar.component(.month, from: now)
        self.selectedDate = calendar.startOfDay(for: now)
        self.expenseUseCase = expenseUseCase
        self.categoryUseCase = categoryUseCase
        updateCalendar()
    }

    /// 새 지출 입력 화면을 처음 열 때 선택해 둘 기본(삭제 불가) 카테고리
    func fetchDefaultCategory() async -> Category? {
        try? await categoryUseCase.fetchCategories().first { !$0.isDeletable }
    }

    // MARK: - Input
    func didTapPreviousMonth() {
        if currentMonth == 1 {
            currentMonth = 12
            currentYear -= 1
        } else {
            currentMonth -= 1
        }
        updateCalendar()
    }

    func didTapNextMonth() {
        if currentMonth == 12 {
            currentMonth = 1
            currentYear += 1
        } else {
            currentMonth += 1
        }
        updateCalendar()
    }

    func didSelectYearMonth(year: Int, month: Int) {
        currentYear = year
        currentMonth = month
        updateCalendar()
    }

    func didSelectToday() {
        let today = Calendar.current.startOfDay(for: Date())
        let todayYear = Calendar.current.component(.year, from: today)
        let todayMonth = Calendar.current.component(.month, from: today)
        if todayYear != currentYear || todayMonth != currentMonth {
            currentYear = todayYear
            currentMonth = todayMonth
            updateCalendar()
        } else {
            selectedDate = today
            Task {
                let expenses = await expenseUseCase.fetch(year: currentYear, month: currentMonth)
                updateSelectedDay(from: expenses)
            }
        }
    }

    func didSelectDate(_ date: Date) {
        selectedDate = date
        Task {
            let expenses = await expenseUseCase.fetch(year: currentYear, month: currentMonth)
            updateSelectedDay(from: expenses)
        }
    }

    func didDeleteExpense(at index: Int) {
        let expense = selectedDayExpenses[index]
        Task {
            await expenseUseCase.delete(expense)
            updateCalendar()
        }
    }

    func updateCalendar() {
        Task {
            let expenses = await expenseUseCase.fetch(year: currentYear, month: currentMonth)
            calendarDays = makeCalendarDays(year: currentYear, month: currentMonth, expenses: expenses)
            totalAmount = expenses.reduce(0) { $0 + $1.amount }
            updateSelectedDay(from: expenses)
        }
    }
}

// MARK: - Helper
private extension HomeViewModel {

    func updateSelectedDay(from expenses: [Expense]) {
        let calendar = Calendar.current
        let filtered = expenses.filter {
            calendar.isDate($0.date, inSameDayAs: selectedDate)
        }
        selectedDayExpenses = filtered
        selectedDayTotal = filtered.reduce(0) { $0 + $1.amount }
    }

    func makeCalendarDays(year: Int, month: Int, expenses: [Expense]) -> [CalendarDay] {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = 1

        let calendar = Calendar.current
        guard let firstDay = calendar.date(from: components),
              let range = calendar.range(of: .day, in: .month, for: firstDay) else { return [] }

        let weekday = calendar.component(.weekday, from: firstDay)
        let leadingBlanks = weekday - 1
        let today = calendar.startOfDay(for: Date())

        var days: [CalendarDay] = Array(repeating: CalendarDay(date: nil, amount: nil, isToday: false), count: leadingBlanks)

        for day in range {
            components.day = day
            guard let date = calendar.date(from: components) else { continue }
            let isToday = calendar.isDate(date, inSameDayAs: today)
            let dayExpenses = expenses.filter {
                calendar.isDate($0.date, inSameDayAs: date)
            }
            let amount = dayExpenses.isEmpty ? nil : dayExpenses.reduce(0) { $0 + $1.amount }
            days.append(CalendarDay(date: date, amount: amount, isToday: isToday))
        }

        let totalCells = leadingBlanks + range.count
        calendarWeekCount = Int(ceil(Double(totalCells) / 7.0))

        return days
    }
}
