//
//  SchemaMigrationTests.swift
//  SpendLearning
//
//  Created by 김성훈 on 12/4/26.
//

import Testing
import Foundation
import SwiftData

@Suite("SchemaMigration")
@MainActor
struct SchemaMigrationTests {

    @Test("V1 스토어를 V2로 열면 지출과 카테고리가 보존되고 학습 예시를 저장할 수 있다")
    func migrateV1ToV2() throws {
        let storeURL = FileManager.default.temporaryDirectory
            .appending(path: "SchemaMigrationTests-\(UUID().uuidString).store")
        defer { removeStoreFiles(at: storeURL) }

        let categoryID = UUID()
        let expenseID = UUID()

        // v1.0.x 사용자 기기 상태를 재현
        do {
            let v1Container = try ModelContainer(
                for: Schema(versionedSchema: SpendLearningSchemaV1.self),
                configurations: ModelConfiguration(url: storeURL)
            )
            let context = ModelContext(v1Container)
            context.insert(CategoryModel(id: categoryID, name: "식비", emoji: "🍚", order: 0, isDefault: true, isDeletable: true))
            context.insert(ExpenseModel(id: expenseID, date: Date(), categoryID: categoryID, memo: "점심 김치찌개", amount: 9000))
            context.insert(SpendLearningSchemaV1.PredictionModel(
                id: "2026-12",
                dataCount: 1,
                createdAt: Date(),
                dailyPredictionsData: Data(),
                categoryPredictionsData: Data()
            ))
            try context.save()
        }

        let v2Container = try ModelContainer(
            for: Schema(versionedSchema: SpendLearningSchemaV2.self),
            migrationPlan: SpendLearningMigrationPlan.self,
            configurations: ModelConfiguration(url: storeURL)
        )
        let context = ModelContext(v2Container)

        let expenses = try context.fetch(FetchDescriptor<ExpenseModel>())
        #expect(expenses.map(\.id) == [expenseID])
        #expect(expenses.first?.memo == "점심 김치찌개")
        #expect(try context.fetch(FetchDescriptor<CategoryModel>()).map(\.id) == [categoryID])

        context.insert(CategoryExampleModel(
            memo: "점심 김치찌개",
            normalizedMemo: "점심 김치찌개",
            categoryID: categoryID,
            vectorData: Data(),
            modelIdentifier: "model",
            isSeed: false,
            updatedAt: Date()
        ))
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<CategoryExampleModel>()) == 1)
    }

    private func removeStoreFiles(at url: URL) {
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: url.path + suffix))
        }
    }
}
