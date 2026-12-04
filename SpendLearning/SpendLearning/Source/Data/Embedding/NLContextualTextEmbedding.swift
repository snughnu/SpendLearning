//
//  NLContextualTextEmbedding.swift
//  SpendLearning
//
//  Created by 김성훈 on 12/4/26.
//

import Foundation
import NaturalLanguage

/// Apple NaturalLanguage의 문맥 임베딩으로 텍스트를 벡터화한다.
/// `NLEmbedding.sentenceEmbedding`은 한국어를 지원하지 않아, 토큰별 벡터를 평균 내 문장 벡터를 만든다.
actor NLContextualTextEmbedding: TextEmbeddingProtocol {

    private let language: NLLanguage
    private let embedding: NLContextualEmbedding?
    private var isLoaded = false
    /// 동시에 여러 곳에서 prepare를 호출해도 모델 데이터 요청은 한 번만 하도록 진행 중인 작업을 공유한다.
    private var preparingTask: Task<Void, Error>?

    init(language: NLLanguage = .korean) {
        self.language = language
        self.embedding = NLContextualEmbedding(language: language)
    }

    var modelIdentifier: String? {
        embedding?.modelIdentifier
    }

    var isReady: Bool {
        isLoaded
    }

    func prepare() async throws {
        if isLoaded { return }
        if let preparingTask {
            return try await preparingTask.value
        }

        let task = Task { try await loadEmbedding() }
        preparingTask = task
        defer { preparingTask = nil }
        try await task.value
    }

    func embed(_ text: String) async throws -> [Float] {
        guard let embedding, isLoaded else { throw TextEmbeddingError.notPrepared }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw TextEmbeddingError.emptyText }

        let result = try embedding.embeddingResult(for: trimmed, language: language)
        let pooled = Self.meanPool(result, text: trimmed, dimension: embedding.dimension)
        guard let vector = Self.l2Normalized(pooled) else { throw TextEmbeddingError.invalidVector }
        return vector
    }
}

// MARK: - Loading

private extension NLContextualTextEmbedding {

    func loadEmbedding() async throws {
        guard let embedding else { throw TextEmbeddingError.unsupportedLanguage }

        // 모델 데이터는 OS가 필요할 때 내려받는다. 이미 있으면 바로 load한다.
        if !embedding.hasAvailableAssets {
            let result = try await embedding.requestAssets()
            guard result == .available else { throw TextEmbeddingError.assetsUnavailable }
        }

        try embedding.load()
        isLoaded = true
    }
}

// MARK: - Pooling

private extension NLContextualTextEmbedding {

    /// 토큰별 벡터를 칸마다 평균 내 문장 하나의 벡터로 만든다. (mean pooling)
    static func meanPool(_ result: NLContextualEmbeddingResult, text: String, dimension: Int) -> [Double] {
        var sum = [Double](repeating: 0, count: dimension)
        var tokenCount = 0

        result.enumerateTokenVectors(in: text.startIndex..<text.endIndex) { vector, _ in
            for index in 0..<min(vector.count, dimension) {
                sum[index] += vector[index]
            }
            tokenCount += 1
            return true
        }

        guard tokenCount > 0 else { return [] }
        return sum.map { $0 / Double(tokenCount) }
    }

    /// 길이가 1이 되도록 각 칸을 벡터 길이로 나눈다. 내적만으로 코사인 유사도를 구할 수 있게 하기 위함.
    static func l2Normalized(_ vector: [Double]) -> [Float]? {
        let length = vector.reduce(0) { $0 + $1 * $1 }.squareRoot()
        guard length > 0, length.isFinite else { return nil }
        return vector.map { Float($0 / length) }
    }
}
