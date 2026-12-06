//
//  SpendLearningSchema.swift
//  SpendLearning
//
//  Created by 김성훈 on 12/3/26.
//

import Foundation
import SwiftData

// MARK: - V1

/// v1.0.2까지 사용자 기기에 저장된 스키마
enum SpendLearningSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [ExpenseModel.self, CategoryModel.self, PredictionModel.self]
    }

    /// 지출 예측 기능(v2에서 제거)이 사용하던 모델
    @Model
    final class PredictionModel {

        var id: String
        var dataCount: Int
        var createdAt: Date
        private var dailyPredictionsData: Data
        private var categoryPredictionsData: Data

        init(
            id: String,
            dataCount: Int,
            createdAt: Date,
            dailyPredictionsData: Data,
            categoryPredictionsData: Data
        ) {
            self.id = id
            self.dataCount = dataCount
            self.createdAt = createdAt
            self.dailyPredictionsData = dailyPredictionsData
            self.categoryPredictionsData = categoryPredictionsData
        }
    }
}

// MARK: - V2

/// 현재 스키마 (앱 v2.0)
enum SpendLearningSchemaV2: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [ExpenseModel.self, CategoryModel.self, CategoryExampleModel.self]
    }
}

// MARK: - Migration Plan

enum SpendLearningMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [SpendLearningSchemaV1.self, SpendLearningSchemaV2.self]
    }

    static var stages: [MigrationStage] {
        [migrateV1toV2]
    }

    static var migrateV1toV2: MigrationStage {
        .lightweight(
            fromVersion: SpendLearningSchemaV1.self,
            toVersion: SpendLearningSchemaV2.self
        )
    }
}
