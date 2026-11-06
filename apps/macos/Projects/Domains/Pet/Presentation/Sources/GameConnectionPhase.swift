public enum GameConnectionPhase: String, Equatable {
    case local, checking, pending, connected, conflict, needsReview

    public var title: String {
        switch self {
        case .local: "이 Mac에 저장됨"
        case .checking: "저장 상태 확인 중"
        case .pending: "동기화 대기 중"
        case .connected: "서버 연결됨"
        case .conflict: "저장본 선택 필요"
        case .needsReview: "기존 모험 확인 필요"
        }
    }
    public var needsAttention: Bool { self == .pending || self == .conflict || self == .needsReview }
}
