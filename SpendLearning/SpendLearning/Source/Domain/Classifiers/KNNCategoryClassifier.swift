//
//  KNNCategoryClassifier.swift
//  SpendLearning
//
//  Created by 김성훈 on 12/4/26.
//

import Foundation

/// 메모 벡터와 가장 가까운 학습 예시 k개의 투표로 카테고리를 고르는 분류기.
/// 임베딩 방식과 무관하게 벡터만 다루며, 상태를 갖지 않는다.
struct KNNCategoryClassifier {

    /// 투표에 참여할 이웃 수
    let k: Int
    /// 사용자가 확정한 예시의 투표 가중치
    let userWeight: Float
    /// 시드 예시의 투표 가중치
    let seedWeight: Float
    /// 가장 가까운 이웃의 유사도가 이 값보다 낮으면 추천하지 않는다.
    let minimumSimilarity: Float

    /// minimumSimilarity 0.8
    /// NLContextualEmbedding(.korean) 기준 시드 500개 측정에서 약 83%의 메모에 추천하고
    /// 추천했을 때 정확도는 약 62% (기준선 없음: 100% / 57.6%)
    init(
        k: Int = 3,
        userWeight: Float = 2.0,
        seedWeight: Float = 1.0,
        minimumSimilarity: Float = 0.8
    ) {
        self.k = max(1, k)
        self.userWeight = userWeight
        self.seedWeight = seedWeight
        self.minimumSimilarity = minimumSimilarity
    }

    /// 메모의 카테고리 ID를 추천한다. 추천할 근거가 부족하면 nil.
    /// - Parameters:
    ///   - memo: 사용자가 입력한 메모 원문 (완전 일치 판단용)
    ///   - vector: 메모의 정규화된 임베딩. 임베딩이 준비되지 않았으면 nil을 넘겨 완전 일치만 사용한다.
    ///   - examples: 현재 존재하는 카테고리의 학습 예시
    func classify(memo: String, vector: [Float]?, examples: [CategoryExample]) -> UUID? {
        let normalizedMemo = CategoryExample.normalize(memo)
        guard !normalizedMemo.isEmpty else { return nil }

        if let exactMatch = latestExactUserMatch(for: normalizedMemo, in: examples) {
            return exactMatch.categoryID
        }

        guard let vector, !vector.isEmpty else { return nil }
        return nearestNeighborVote(for: vector, in: examples)
    }
}

// MARK: - Exact Match

private extension KNNCategoryClassifier {

    /// 사용자가 같은 메모를 저장한 적이 있으면 그 결정을 그대로 따른다. 여러 개면 가장 최근 것.
    func latestExactUserMatch(for normalizedMemo: String, in examples: [CategoryExample]) -> CategoryExample? {
        examples
            .filter { $0.source == .user && $0.normalizedMemo == normalizedMemo }
            .max { $0.updatedAt < $1.updatedAt }
    }
}

// MARK: - kNN

private extension KNNCategoryClassifier {

    struct Neighbor {
        let example: CategoryExample
        let similarity: Float
    }

    struct Tally {
        var score: Float = 0
        var bestSimilarity: Float = -.infinity
    }

    func nearestNeighborVote(for vector: [Float], in examples: [CategoryExample]) -> UUID? {
        // 임베딩 모델이 바뀌는 도중 등 차원이 다른 벡터는 비교할 수 없으므로 제외한다.
        let neighbors = examples
            .filter { $0.vector.count == vector.count }
            .map { Neighbor(example: $0, similarity: Self.cosineSimilarity(vector, $0.vector)) }
            .sorted { $0.similarity > $1.similarity }
            .prefix(k)

        guard let nearest = neighbors.first, nearest.similarity >= minimumSimilarity else { return nil }

        var tallies: [UUID: Tally] = [:]
        for neighbor in neighbors {
            let categoryID = neighbor.example.categoryID
            var tally = tallies[categoryID] ?? Tally()
            tally.score += max(neighbor.similarity, 0) * weight(for: neighbor.example.source)
            tally.bestSimilarity = max(tally.bestSimilarity, neighbor.similarity)
            tallies[categoryID] = tally
        }

        // 점수가 같으면 가장 가까운 이웃을 가진 카테고리, 그래도 같으면 ID 순으로 결정해 결과를 고정한다.
        return tallies.max { lhs, rhs in
            if lhs.value.score != rhs.value.score { return lhs.value.score < rhs.value.score }
            if lhs.value.bestSimilarity != rhs.value.bestSimilarity {
                return lhs.value.bestSimilarity < rhs.value.bestSimilarity
            }
            return lhs.key.uuidString > rhs.key.uuidString
        }?.key
    }

    func weight(for source: CategoryExample.Source) -> Float {
        switch source {
        case .seed: seedWeight
        case .user: userWeight
        }
    }

    /// 두 벡터 모두 L2 정규화돼 있다고 가정하므로 내적이 곧 코사인 유사도다.
    static func cosineSimilarity(_ lhs: [Float], _ rhs: [Float]) -> Float {
        var sum: Float = 0
        for index in lhs.indices {
            sum += lhs[index] * rhs[index]
        }
        return sum
    }
}

