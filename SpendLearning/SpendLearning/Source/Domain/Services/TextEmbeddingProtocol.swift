//
//  TextEmbeddingProtocol.swift
//  SpendLearning
//
//  Created by 김성훈 on 12/4/26.
//

import Foundation

/// 텍스트를 의미 벡터로 바꾸는 임베딩.
nonisolated protocol TextEmbeddingProtocol: Sendable {

    /// 벡터를 만든 모델의 식별자. 저장된 벡터를 지금 모델의 벡터와 비교할 수 있는지 판단하는 데 쓴다.
    /// 이 기기에서 임베딩을 쓸 수 없으면 nil.
    var modelIdentifier: String? { get async }

    /// `embed`를 바로 호출할 수 있는 상태인지
    var isReady: Bool { get async }

    /// 임베딩 모델을 쓸 수 있게 준비한다. 필요하면 모델 데이터를 내려받으므로 오래 걸릴 수 있다.
    func prepare() async throws

    /// 텍스트를 L2 정규화된(길이 1) 벡터로 바꾼다. `prepare()`가 끝나기 전에는 에러를 던진다.
    func embed(_ text: String) async throws -> [Float]
}

nonisolated enum TextEmbeddingError: Error, Equatable {
    /// 이 기기/OS에서 해당 언어의 임베딩을 지원하지 않음
    case unsupportedLanguage
    /// 모델 데이터를 내려받지 못함 (오프라인, 저장 공간 부족 등)
    case assetsUnavailable
    /// `prepare()`가 끝나지 않은 상태에서 `embed` 호출
    case notPrepared
    /// 공백뿐인 텍스트
    case emptyText
    /// 벡터를 만들지 못함 (토큰 없음 등)
    case invalidVector
}
