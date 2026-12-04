//
//  SceneDelegate.swift
//  SpendLearning
//
//  Created by 김성훈 on 7/1/26.
//

import UIKit
import SwiftData

class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = (scene as? UIWindowScene) else { return }

        window = UIWindow(windowScene: windowScene)
        window?.rootViewController = makeTabBarController()
        window?.makeKeyAndVisible()

        removeLegacyCategoryClassifier()
    }

    /// v1.x의 자모 벡터 kNN 모델은 온디바이스 학습을 위해 Application Support에 사본을 두었다.
    /// v2부터 쓰지 않으므로 남아 있으면 지운다. (학습분은 기존 지출 기록 가져오기로 대체)
    private func removeLegacyCategoryClassifier() {
        let fileManager = FileManager.default
        guard let supportDirectory = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let legacyModelURL = supportDirectory.appendingPathComponent("CategoryClassifier.mlmodelc")
        guard fileManager.fileExists(atPath: legacyModelURL.path) else { return }
        try? fileManager.removeItem(at: legacyModelURL)
    }

    private func makeTabBarController() -> UITabBarController {
        let schema = Schema(versionedSchema: SpendLearningSchemaV2.self)
        let container: ModelContainer
        do {
            container = try ModelContainer(
                for: schema,
                migrationPlan: SpendLearningMigrationPlan.self
            )
        } catch {
            // SwiftData 마이그레이션 실패 시 메모리 전용 스토어로 폴백
            // 스키마 변경 후 이 로그가 찍히면 SpendLearningSchema의 버전 정의와 MigrationPlan 단계를 확인
            print("⚠️ ModelContainer 생성 실패, 메모리 전용으로 폴백: \(error)")
            container = try! ModelContainer(
                for: schema,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true)
            )
        }
        let modelContext = ModelContext(container)

        let categoryRepository = SwiftDataCategoryRepository(modelContext: modelContext)
        let categoryUseCase = CategoryUseCase(repository: categoryRepository)

//        let expenseRepository = MockExpenseRepository()
        let expenseRepository = SwiftDataExpenseRepository(modelContext: modelContext, categoryRepository: categoryRepository)
        let expenseUseCase = ExpenseUseCase(repository: expenseRepository)

        let categorySuggestionUseCase = CategorySuggestionUseCase(
            exampleRepository: SwiftDataCategoryExampleRepository(modelContext: modelContext),
            categoryRepository: categoryRepository,
            expenseRepository: expenseRepository,
            textEmbedding: NLContextualTextEmbedding()
        )
        // 임베딩 모델 다운로드·시드 적재는 오래 걸릴 수 있어 화면 구성을 막지 않고 진행한다.
        // 준비가 끝나기 전에는 학습한 메모의 완전 일치로만 추천한다.
        Task {
            await categorySuggestionUseCase.prepare()
        }

        let homeViewModel = HomeViewModel(expenseUseCase: expenseUseCase, categoryUseCase: categoryUseCase)
        let homeViewController = HomeViewController(
            viewModel: homeViewModel,
            categoryUseCase: categoryUseCase,
            categorySuggestionUseCase: categorySuggestionUseCase
        )
        homeViewController.tabBarItem = UITabBarItem(
            title: "소비",
            image: UIImage(systemName: "wonsign.circle"),
            selectedImage: UIImage(systemName: "wonsign.circle.fill")
        )

        let settingsViewController = SettingsViewController(
            categoryUseCase: categoryUseCase,
            expenseUseCase: expenseUseCase,
            categorySuggestionUseCase: categorySuggestionUseCase
        )
        settingsViewController.tabBarItem = UITabBarItem(
            title: "설정",
            image: UIImage(systemName: "slider.horizontal.3"),
            selectedImage: UIImage(systemName: "slider.horizontal.3")
        )

        let tabBar = UITabBarController()
        tabBar.viewControllers = [homeViewController, settingsViewController]
        tabBar.tabBar.tintColor = .DesignSystem.accent

        return tabBar
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        // Called as the scene is being released by the system.
        // This occurs shortly after the scene enters the background, or when its session is discarded.
        // Release any resources associated with this scene that can be re-created the next time the scene connects.
        // The scene may re-connect later, as its session was not necessarily discarded (see `application:didDiscardSceneSessions` instead).
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        // Called when the scene has moved from an inactive state to an active state.
        // Use this method to restart any tasks that were paused (or not yet started) when the scene was inactive.
    }

    func sceneWillResignActive(_ scene: UIScene) {
        // Called when the scene will move from an active state to an inactive state.
        // This may occur due to temporary interruptions (ex. an incoming phone call).
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        // Called as the scene transitions from the background to the foreground.
        // Use this method to undo the changes made on entering the background.
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        // Called as the scene transitions from the foreground to the background.
        // Use this method to save data, release shared resources, and store enough scene-specific state information
        // to restore the scene back to its current state.
    }
}

