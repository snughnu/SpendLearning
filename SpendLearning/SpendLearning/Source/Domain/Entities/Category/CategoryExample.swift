//
//  CategoryExample.swift
//  SpendLearning
//
//  Created by 김성훈 on 12/4/26.
//

import Foundation

/// 카테고리 추천의 기억장 한 줄: "이 의미(벡터)의 메모는 이 카테고리였다"
struct CategoryExample: Identifiable, Equatable {

    enum Source: Equatable {
        /// 번들 시드 데이터에서 온 예시
        case seed
        /// 사용자가 저장(확정)한 지출에서 온 예시
        case user
    }

    let id: UUID
    let memo: String
    let categoryID: UUID
    /// 임베딩 결과. L2 정규화(길이 1)돼 있어야 한다.
    let vector: [Float]
    let source: Source
    let updatedAt: Date

    init(
        id: UUID = UUID(),
        memo: String,
        categoryID: UUID,
        vector: [Float],
        source: Source,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.memo = memo
        self.categoryID = categoryID
        self.vector = vector
        self.source = source
        self.updatedAt = updatedAt
    }

    var normalizedMemo: String { Self.normalize(memo) }

    /// 완전 일치 비교와 중복 판단에 쓰는 메모 정규화: 앞뒤 공백 제거, 연속 공백 축약, 소문자화
    static func normalize(_ memo: String) -> String {
        memo
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .lowercased()
    }
}
