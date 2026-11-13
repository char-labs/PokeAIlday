import PetDomain
public enum GameConnectionPhase: String, Equatable {
    case local, checking, pending, connected, conflict, needsReview

    public var title: String {
        switch self {
        case .local: L10n.t("이 Mac에 저장됨")
        case .checking: L10n.t("저장 상태 확인 중")
        case .pending: L10n.t("동기화 대기 중")
        case .connected: L10n.t("서버 연결됨")
        case .conflict: L10n.t("저장본 선택 필요")
        case .needsReview: L10n.t("기존 모험 확인 필요")
        }
    }
    public var needsAttention: Bool { self == .pending || self == .conflict || self == .needsReview }
}
