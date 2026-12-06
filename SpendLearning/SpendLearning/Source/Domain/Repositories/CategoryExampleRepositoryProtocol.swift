//
//  CategoryExampleRepositoryProtocol.swift
//  SpendLearning
//
//  Created by 김성훈 on 12/4/26.
//

import Foundation

/// 번들 시드 파일의 한 줄. 카테고리는 이름으로 적혀 있어 저장 전에 ID로 매핑해야 한다.
struct CategorySeedEntry: Equatable {
    let memo: String
    let categoryName: String
}

protocol CategoryExampleRepositoryProtocol {

    /// 모든 학습 예시.
    /// `currentModelIdentifier`와 다른 모델(또는 nil)로 만든 벡터는 비교할 수 없으므로 빈 벡터로 돌려준다.
    /// 빈 벡터 예시는 kNN에서는 빠지고 완전 일치에만 쓰인다.
    func fetchExamples(currentModelIdentifier: String?) async throws -> [CategoryExample]

    /// `currentModelIdentifier`와 다른 모델로 만든, 다시 임베딩해야 하는 예시
    func fetchOutdatedExamples(currentModelIdentifier: String) async throws -> [CategoryExample]

    /// 시드 예시가 하나라도 있는지 (시드 적재 여부 판단)
    func hasSeedExamples() async throws -> Bool

    /// 같은 (정규화된 메모, 카테고리, 출처)가 있으면 벡터와 최근 시각만 갱신하고, 없으면 추가한다.
    func upsert(_ examples: [CategoryExample], modelIdentifier: String) async throws

    /// 다시 임베딩한 벡터로 교체한다. (예시 ID → 새 벡터)
    func updateVectors(_ vectors: [UUID: [Float]], modelIdentifier: String) async throws

    /// 더 이상 존재하지 않는 카테고리의 예시를 지운다.
    func deleteExamples(notIn categoryIDs: Set<UUID>) async throws

    /// 사용자가 쌓은 예시만 지운다. (시드는 유지)
    func deleteUserExamples() async throws

    /// 번들의 시드 파일을 읽는다.
    func loadSeedEntries() throws -> [CategorySeedEntry]

    /// 기존 지출 기록을 학습 예시로 가져오는 작업을 이미 했는지
    var isExpenseHistoryImported: Bool { get }

    func markExpenseHistoryImported()
}
