//
//  AppDependencies.swift
//  SpendLearning
//
//  Created by 김성훈 on 12/6/26.
//

import Foundation
import SwiftData

/// 앱 전체에서 하나만 있어야 하는 저장소·UseCase를 한 번 조립해 보관한다.
/// 장면이 다시 연결되어도 새로 만들지 않도록 AppDelegate가 소유한다.
final class AppDependencies {

    let categoryUseCase: CategoryUseCaseProtocol
    let expenseUseCase: ExpenseUseCaseProtocol
    let categorySuggestionUseCase: CategorySuggestionUseCaseProtocol

    init() {
        let modelContext = ModelContext(Self.makeModelContainer())

        let categoryRepository = SwiftDataCategoryRepository(modelContext: modelContext)
        let expenseRepository = SwiftDataExpenseRepository(modelContext: modelContext, categoryRepository: categoryRepository)

        categoryUseCase = CategoryUseCase(repository: categoryRepository)
        expenseUseCase = ExpenseUseCase(repository: expenseRepository)
        categorySuggestionUseCase = CategorySuggestionUseCase(
            exampleRepository: SwiftDataCategoryExampleRepository(modelContext: modelContext),
            categoryRepository: categoryRepository,
            expenseRepository: expenseRepository,
            textEmbedding: NLContextualTextEmbedding()
        )
    }

    /// 앱 실행 시 한 번 하는 준비 작업
    func start() {
        Self.removeLegacyCategoryClassifier()

        // 임베딩 모델 다운로드·시드 적재는 오래 걸릴 수 있어 화면 구성을 막지 않고 진행한다.
        // 준비가 끝나기 전에는 학습한 메모의 완전 일치로만 추천한다.
        Task { [categorySuggestionUseCase] in
            await categorySuggestionUseCase.prepare()
        }
    }
}

// MARK: - Private

private extension AppDependencies {

    static func makeModelContainer() -> ModelContainer {
        let schema = Schema(versionedSchema: SpendLearningSchemaV2.self)
        do {
            return try ModelContainer(for: schema, migrationPlan: SpendLearningMigrationPlan.self)
        } catch {
            // SwiftData 마이그레이션 실패 시 메모리 전용 스토어로 폴백
            // 스키마 변경 후 이 로그가 찍히면 SpendLearningSchema의 버전 정의와 MigrationPlan 단계를 확인
            print("⚠️ ModelContainer 생성 실패, 메모리 전용으로 폴백: \(error)")
            return try! ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
    }

    /// v1.x의 자모 벡터 kNN 모델은 온디바이스 학습을 위해 Application Support에 사본을 두었다.
    /// v2부터 쓰지 않으므로 남아 있으면 지운다. (학습분은 기존 지출 기록 가져오기로 대체)
    static func removeLegacyCategoryClassifier() {
        let fileManager = FileManager.default
        guard let supportDirectory = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let legacyModelURL = supportDirectory.appendingPathComponent("CategoryClassifier.mlmodelc")
        guard fileManager.fileExists(atPath: legacyModelURL.path) else { return }
        try? fileManager.removeItem(at: legacyModelURL)
    }
}
