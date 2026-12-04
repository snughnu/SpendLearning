//
//  KNNCategoryClassifierTests.swift
//  SpendLearning
//
//  Created by 김성훈 on 12/4/26.
//

import Testing
import Foundation

@Suite("KNNCategoryClassifier")
struct KNNCategoryClassifierTests {

    private let food = UUID()
    private let cafe = UUID()
    private let query: [Float] = [1, 0]

    /// query([1, 0])와의 코사인 유사도가 정확히 similarity인 단위 벡터
    private func vector(similarity: Float) -> [Float] {
        [similarity, (1 - similarity * similarity).squareRoot()]
    }

    private func example(
        _ memo: String = "메모",
        category: UUID,
        similarity: Float,
        source: CategoryExample.Source = .seed,
        updatedAt: Date = Date()
    ) -> CategoryExample {
        CategoryExample(
            memo: memo,
            categoryID: category,
            vector: vector(similarity: similarity),
            source: source,
            updatedAt: updatedAt
        )
    }

    // MARK: - kNN 투표

    @Test("가장 가까운 이웃 k개 중 다수인 카테고리를 추천한다")
    func majorityVote() {
        let sut = KNNCategoryClassifier(k: 3)
        let examples = [
            example(category: food, similarity: 0.9),
            example(category: food, similarity: 0.85),
            example(category: cafe, similarity: 0.95),
            example(category: cafe, similarity: 0.1),
        ]

        #expect(sut.classify(memo: "점심", vector: query, examples: examples) == food)
    }

    @Test("k개 밖의 이웃은 투표에 참여하지 않는다")
    func onlyTopKVote() {
        let sut = KNNCategoryClassifier(k: 1)
        let examples = [
            example(category: food, similarity: 0.9),
            example(category: food, similarity: 0.85),
            example(category: cafe, similarity: 0.95),
        ]

        #expect(sut.classify(memo: "점심", vector: query, examples: examples) == cafe)
    }

    @Test("사용자 예시는 시드보다 큰 가중치로 투표한다")
    func userExampleOutweighsSeeds() {
        let examples = [
            example(category: cafe, similarity: 0.9, source: .seed),
            example(category: cafe, similarity: 0.9, source: .seed),
            example(category: food, similarity: 0.95, source: .user),
        ]

        let weighted = KNNCategoryClassifier(k: 3, userWeight: 2, seedWeight: 1)
        let unweighted = KNNCategoryClassifier(k: 3, userWeight: 1, seedWeight: 1)

        #expect(weighted.classify(memo: "점심", vector: query, examples: examples) == food)
        #expect(unweighted.classify(memo: "점심", vector: query, examples: examples) == cafe)
    }

    @Test("점수가 같으면 더 가까운 이웃을 가진 카테고리를 추천한다")
    func tieBreaksByNearestNeighbor() {
        let sut = KNNCategoryClassifier(k: 3, userWeight: 2, seedWeight: 1, minimumSimilarity: 0.5)
        // cafe: 0.875 + 0.625 = 1.5, food: 0.75 × 2 = 1.5
        let examples = [
            example(category: cafe, similarity: 0.875),
            example(category: cafe, similarity: 0.625),
            example(category: food, similarity: 0.75, source: .user),
        ]

        #expect(sut.classify(memo: "점심", vector: query, examples: examples) == cafe)
    }

    // MARK: - 기준선

    @Test("가장 가까운 이웃도 기준선보다 멀면 추천하지 않는다")
    func belowMinimumSimilarityReturnsNil() {
        let sut = KNNCategoryClassifier(minimumSimilarity: 0.7)
        let examples = [example(category: food, similarity: 0.69)]

        #expect(sut.classify(memo: "점심", vector: query, examples: examples) == nil)
    }

    @Test("가장 가까운 이웃이 기준선 이상이면 추천한다")
    func atMinimumSimilarityReturnsCategory() {
        let sut = KNNCategoryClassifier(minimumSimilarity: 0.5)
        let examples = [example(category: food, similarity: 0.5)]

        #expect(sut.classify(memo: "점심", vector: query, examples: examples) == food)
    }

    // MARK: - 완전 일치

    @Test("사용자 예시와 메모가 완전히 같으면 벡터 거리와 관계없이 그 카테고리를 추천한다")
    func exactUserMatchWins() {
        let sut = KNNCategoryClassifier()
        let examples = [
            example("스타벅스", category: food, similarity: 0, source: .user),
            example(category: cafe, similarity: 0.99),
        ]

        #expect(sut.classify(memo: "  스타벅스 ", vector: query, examples: examples) == food)
    }

    @Test("완전 일치하는 사용자 예시가 여러 개면 가장 최근 것을 따른다")
    func latestExactUserMatchWins() {
        let sut = KNNCategoryClassifier()
        let examples = [
            example("이마트", category: food, similarity: 0, source: .user, updatedAt: Date(timeIntervalSince1970: 100)),
            example("이마트", category: cafe, similarity: 0, source: .user, updatedAt: Date(timeIntervalSince1970: 200)),
        ]

        #expect(sut.classify(memo: "이마트", vector: query, examples: examples) == cafe)
    }

    @Test("시드 예시는 메모가 같아도 완전 일치로 확정하지 않는다")
    func exactSeedMatchIsNotShortcut() {
        let sut = KNNCategoryClassifier()
        let examples = [
            example("스타벅스", category: food, similarity: 0),
            example(category: cafe, similarity: 0.9),
        ]

        #expect(sut.classify(memo: "스타벅스", vector: query, examples: examples) == cafe)
    }

    @Test("임베딩이 없으면 완전 일치만 사용한다")
    func nilVectorUsesExactMatchOnly() {
        let sut = KNNCategoryClassifier()
        let examples = [
            example("스타벅스", category: cafe, similarity: 0.9, source: .user),
            example("점심", category: food, similarity: 0.9),
        ]

        #expect(sut.classify(memo: "스타벅스", vector: nil, examples: examples) == cafe)
        #expect(sut.classify(memo: "점심", vector: nil, examples: examples) == nil)
    }

    // MARK: - 예외 입력

    @Test("예시가 없거나 메모가 비어 있으면 추천하지 않는다")
    func emptyInputsReturnNil() {
        let sut = KNNCategoryClassifier()

        #expect(sut.classify(memo: "점심", vector: query, examples: []) == nil)
        #expect(sut.classify(memo: "   ", vector: query, examples: [example(category: food, similarity: 0.9)]) == nil)
    }

    @Test("차원이 다른 벡터의 예시는 비교에서 제외한다")
    func mismatchedDimensionIsIgnored() {
        let sut = KNNCategoryClassifier()
        let examples = [
            CategoryExample(memo: "옛 모델", categoryID: cafe, vector: [1, 0, 0], source: .seed),
            example(category: food, similarity: 0.9),
        ]

        #expect(sut.classify(memo: "점심", vector: query, examples: examples) == food)
    }

    // MARK: - 메모 정규화

    @Test("메모 정규화는 앞뒤 공백 제거, 연속 공백 축약, 소문자화를 한다")
    func normalizeMemo() {
        #expect(CategoryExample.normalize("  Star   Bucks \n") == "star bucks")
    }
}
