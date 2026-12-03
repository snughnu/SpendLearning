//
//  ExpenseInputViewController.swift
//  SpendLearning
//
//  Created by 김성훈 on 7/2/26.
//

import UIKit
import Combine

final class ExpenseInputViewController: UIViewController {

    // MARK: - UI
    private let navigationBar = CustomNavigationBar(
        title: "지출 확인",
        leftButtonTitle: "뒤로",
        rightButtonTitle: "저장"
    )
    private let cardView = UIView()

    private let memoFieldLabel = UILabel()
    private let memoTextField = UITextField()
    private let memoSeparator = UIView()

    private let amountFieldLabel = UILabel()
    private let amountTextField = UITextField()
    private let amountUnitLabel = UILabel()
    private let amountSeparator = UIView()

    private let categoryFieldLabel = UILabel()
    private let categoryRow = UIView()
    private let categoryEmojiLabel = UILabel()
    private let categoryNameLabel = UILabel()
    private let categoryChevronImageView = UIImageView()

    private let guideLabel = UILabel()

    // MARK: - Properties
    private let viewModel: NewExpenseViewModel
    private var cancellables = Set<AnyCancellable>()
    private var hasSetInitialFocus = false

    // MARK: - Init
    init(viewModel: NewExpenseViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Lifecycle
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .DesignSystem.background
        setup()
        bindSelectedCategory()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard !hasSetInitialFocus else { return }
        hasSetInitialFocus = true
        memoTextField.becomeFirstResponder()
    }
}

// MARK: - Actions
private extension ExpenseInputViewController {

    @objc func didTapSave() {
        Task {
            await viewModel.didSaveExpense()
            dismiss(animated: true)
        }
    }

    @objc func didTapBack() {
        dismiss(animated: true)
    }

    @objc func didTapCategoryRow() {
        let categorySelectVC = CategorySelectViewController(viewModel: viewModel)
        categorySelectVC.modalPresentationStyle = .fullScreen
        categorySelectVC.onCategorySelected = { [weak categorySelectVC] in
            categorySelectVC?.dismiss(animated: true)
        }
        present(categorySelectVC, animated: true)
    }

    @objc func amountDidChange() {
        let digitsOnly = (amountTextField.text ?? "").filter { $0.isNumber }
        let amount = Int(digitsOnly) ?? 0
        viewModel.didInputAmount(amount)
        amountTextField.text = amount == 0 ? "" : amount.formatted()
    }
}

// MARK: - UITextFieldDelegate
extension ExpenseInputViewController: UITextFieldDelegate {

    func textFieldDidChangeSelection(_ textField: UITextField) {
        guard textField == memoTextField else { return }
        viewModel.didInputMemo(textField.text ?? "")
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        guard textField == memoTextField else { return true }
        amountTextField.becomeFirstResponder()
        return false
    }
}

// MARK: - Helper
private extension ExpenseInputViewController {

    func setup() {
        setupNavigationBar()
        setupCardView()
        setupMemoField()
        setupAmountField()
        setupCategoryRow()
        setupGuideLabel()
        setupConstraints()
        updateCategoryDisplay(viewModel.selectedCategory, animated: false)
    }

    func setupNavigationBar() {
        navigationBar.onLeftAction = { [weak self] in
            self?.didTapBack()
        }
        navigationBar.onRightAction = { [weak self] in
            self?.didTapSave()
        }
    }

    func setupCardView() {
        cardView.backgroundColor = .DesignSystem.surface
        cardView.layer.cornerRadius = 16

        [navigationBar, cardView].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview($0)
        }
    }

    func setupMemoField() {
        configureFieldLabel(memoFieldLabel, text: "메모")

        memoTextField.text = viewModel.initialMemo
        memoTextField.placeholder = "메모를 남겨보세요"
        memoTextField.font = .systemFont(ofSize: 16)
        memoTextField.autocapitalizationType = .none
        memoTextField.autocorrectionType = .no
        memoTextField.returnKeyType = .next
        memoTextField.delegate = self

        memoSeparator.backgroundColor = .DesignSystem.separator

        [memoFieldLabel, memoTextField, memoSeparator].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            cardView.addSubview($0)
        }
    }

    func setupAmountField() {
        configureFieldLabel(amountFieldLabel, text: "금액")

        amountTextField.text = viewModel.initialAmount == 0 ? "" : viewModel.initialAmount.formatted()
        amountTextField.placeholder = "0"
        amountTextField.font = .systemFont(ofSize: 20, weight: .semibold)
        amountTextField.textColor = .DesignSystem.primary
        amountTextField.keyboardType = .numberPad
        amountTextField.addTarget(self, action: #selector(amountDidChange), for: .editingChanged)

        amountUnitLabel.text = "원"
        amountUnitLabel.font = .systemFont(ofSize: 20, weight: .semibold)
        amountUnitLabel.textColor = .DesignSystem.primary

        amountSeparator.backgroundColor = .DesignSystem.separator

        [amountFieldLabel, amountTextField, amountUnitLabel, amountSeparator].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            cardView.addSubview($0)
        }
    }

    func setupCategoryRow() {
        configureFieldLabel(categoryFieldLabel, text: "카테고리")

        categoryEmojiLabel.font = .systemFont(ofSize: 20)

        categoryNameLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        categoryNameLabel.textColor = .DesignSystem.primary

        categoryChevronImageView.image = UIImage(systemName: "chevron.right")
        categoryChevronImageView.tintColor = .DesignSystem.subtitle
        categoryChevronImageView.contentMode = .scaleAspectFit

        categoryRow.isUserInteractionEnabled = true
        categoryRow.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(didTapCategoryRow)))

        [categoryEmojiLabel, categoryNameLabel, categoryChevronImageView].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            categoryRow.addSubview($0)
        }
        [categoryFieldLabel, categoryRow].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            cardView.addSubview($0)
        }
    }

    func setupGuideLabel() {
        guideLabel.text = """
        메모를 입력하면 카테고리가 자동으로 선택돼요.
        저장할수록 더 정확해져요.
        카테고리를 직접 고르면 자동 선택은 멈춰요.
        """
        guideLabel.font = .systemFont(ofSize: 13, weight: .regular)
        guideLabel.textColor = .DesignSystem.subtitle
        guideLabel.numberOfLines = 0

        guideLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(guideLabel)
    }

    func configureFieldLabel(_ label: UILabel, text: String) {
        label.text = text
        label.font = .systemFont(ofSize: 13, weight: .regular)
        label.textColor = .DesignSystem.subtitle
    }

    func setupConstraints() {
        NSLayoutConstraint.activate([
            navigationBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            navigationBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            navigationBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            cardView.topAnchor.constraint(equalTo: navigationBar.bottomAnchor, constant: 24),
            cardView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            cardView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),

            // 안내 문구
            guideLabel.topAnchor.constraint(equalTo: cardView.bottomAnchor, constant: 12),
            guideLabel.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 16),
            guideLabel.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -16),

            // 메모
            memoFieldLabel.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 16),
            memoFieldLabel.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 16),

            memoTextField.topAnchor.constraint(equalTo: memoFieldLabel.bottomAnchor, constant: 4),
            memoTextField.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 16),
            memoTextField.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -16),

            memoSeparator.topAnchor.constraint(equalTo: memoTextField.bottomAnchor, constant: 16),
            memoSeparator.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 16),
            memoSeparator.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -16),
            memoSeparator.heightAnchor.constraint(equalToConstant: 1),

            // 금액
            amountFieldLabel.topAnchor.constraint(equalTo: memoSeparator.bottomAnchor, constant: 16),
            amountFieldLabel.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 16),

            amountTextField.topAnchor.constraint(equalTo: amountFieldLabel.bottomAnchor, constant: 4),
            amountTextField.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 16),
            amountTextField.trailingAnchor.constraint(equalTo: amountUnitLabel.leadingAnchor, constant: -4),

            amountUnitLabel.firstBaselineAnchor.constraint(equalTo: amountTextField.firstBaselineAnchor),
            amountUnitLabel.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -16),

            amountSeparator.topAnchor.constraint(equalTo: amountTextField.bottomAnchor, constant: 16),
            amountSeparator.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 16),
            amountSeparator.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -16),
            amountSeparator.heightAnchor.constraint(equalToConstant: 1),

            // 카테고리
            categoryFieldLabel.topAnchor.constraint(equalTo: amountSeparator.bottomAnchor, constant: 16),
            categoryFieldLabel.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 16),

            categoryRow.topAnchor.constraint(equalTo: categoryFieldLabel.bottomAnchor, constant: 8),
            categoryRow.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 16),
            categoryRow.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -16),
            categoryRow.heightAnchor.constraint(equalToConstant: 28),
            categoryRow.bottomAnchor.constraint(equalTo: cardView.bottomAnchor, constant: -16),

            categoryEmojiLabel.leadingAnchor.constraint(equalTo: categoryRow.leadingAnchor),
            categoryEmojiLabel.centerYAnchor.constraint(equalTo: categoryRow.centerYAnchor),

            categoryNameLabel.leadingAnchor.constraint(equalTo: categoryEmojiLabel.trailingAnchor, constant: 8),
            categoryNameLabel.centerYAnchor.constraint(equalTo: categoryRow.centerYAnchor),

            categoryChevronImageView.trailingAnchor.constraint(equalTo: categoryRow.trailingAnchor),
            categoryChevronImageView.centerYAnchor.constraint(equalTo: categoryRow.centerYAnchor),
            categoryChevronImageView.widthAnchor.constraint(equalToConstant: 14),
            categoryChevronImageView.heightAnchor.constraint(equalToConstant: 20),
        ])
    }

    func bindSelectedCategory() {
        viewModel.$selectedCategory
            .dropFirst()
            .removeDuplicates { $0?.id == $1?.id }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] category in
                self?.updateCategoryDisplay(category, animated: true)
            }
            .store(in: &cancellables)
    }

    func updateCategoryDisplay(_ category: Category?, animated: Bool) {
        let apply = { [weak self] in
            self?.categoryEmojiLabel.text = category?.emoji ?? "📦"
            self?.categoryNameLabel.text = category?.displayName ?? "기타"
        }
        guard animated else {
            apply()
            return
        }

        UIView.transition(
            with: categoryRow,
            duration: 0.25,
            options: .transitionCrossDissolve,
            animations: apply
        )
    }
}
