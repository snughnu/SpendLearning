//
//  CategoryExampleModel.swift
//  SpendLearning
//
//  Created by 김성훈 on 12/4/26.
//

import Foundation
import SwiftData

@Model
final class CategoryExampleModel {

    var id: UUID
    var memo: String
    /// 중복 판단용 (`CategoryExample.normalize`)
    var normalizedMemo: String
    var categoryID: UUID
    /// [Float]를 그대로 직렬화한 값 (512차원 기준 약 2KB)
    var vectorData: Data
    /// 벡터를 만든 임베딩 모델. 현재 모델과 다르면 메모 원문으로 다시 임베딩해야 한다.
    var modelIdentifier: String
    var isSeed: Bool
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        memo: String,
        normalizedMemo: String,
        categoryID: UUID,
        vectorData: Data,
        modelIdentifier: String,
        isSeed: Bool,
        updatedAt: Date
    ) {
        self.id = id
        self.memo = memo
        self.normalizedMemo = normalizedMemo
        self.categoryID = categoryID
        self.vectorData = vectorData
        self.modelIdentifier = modelIdentifier
        self.isSeed = isSeed
        self.updatedAt = updatedAt
    }
}
