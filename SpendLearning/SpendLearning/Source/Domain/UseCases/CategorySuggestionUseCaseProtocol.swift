//
//  CategorySuggestionUseCaseProtocol.swift
//  SpendLearning
//
//  Created by 김성훈 on 12/4/26.
//

import Foundation

protocol CategorySuggestionUseCaseProtocol {

    /// 임베딩 준비, 시드 적재, 기존 지출 가져오기, 재임베딩, 삭제된 카테고리 예시 정리.
    /// 앱 시작 시 백그라운드로 한 번 호출한다. 실패해도 추천은 완전 일치로 동작한다.
    func prepare() async

    /// 메모에 어울리는 카테고리. 근거가 부족하면 nil.
    func suggestCategory(for memo: String) async -> Category?

    /// 사용자가 확정한 (메모, 카테고리)를 학습 예시로 기억한다.
    func learn(memo: String, category: Category) async

    /// 사용자가 쌓은 학습 예시를 지운다. (시드는 유지)
    func resetLearning() async throws
}
