/// Korean labels for analytics property values, applied when an event leaves the app.
/// Event and property names stay English; their Korean display names live in Mixpanel Lexicon
/// (see the 2026-11-11 instrumentation plan). Code and tests keep using the English codes.
enum AnalyticsValueLabel {
    private static let commands: [String: String] = [
        "startBattle": "전투 시작", "strike": "공격", "capture": "포획 시도", "runAway": "도망",
        "switchGym": "교체", "resolveVictory": "승리 후 처리", "useItem": "아이템 사용",
        "purchase": "구매", "rest": "휴식", "chooseActive": "대표 포켓몬 변경", "release": "놓아주기",
        "startGym": "관장 도전", "forfeitGym": "관장전 포기",
        "learnMove": "기술 배우기", "acceptEvolution": "진화 수락", "cancelEvolution": "진화 취소",
    ]
    private static let surfaces: [String: String] = [
        "status": "상태", "party": "파티", "summary": "포켓몬 요약", "battle": "배틀", "bag": "가방",
        "store": "상점", "badges": "배지", "account": "저장·설정", "evolution": "진화 연출",
    ]
    private static let failures: [String: String] = [
        "encodeFailed": "인코딩 실패", "writeFailed": "쓰기 실패", "unsupportedVersion": "지원하지 않는 버전",
    ]
    private static let byProperty: [String: [String: String]] = [
        "source": ["activity": "활동", "command": "명령"],
        "growthSource": ["token": "토큰", "battle": "배틀", "other": "기타"],
        "tokenUsageBucket": [
            "under_10000": "1만 미만", "10000_to_39999": "1만 이상~4만 미만", "40000_to_99999": "4만 이상~10만 미만",
            "100000_to_499999": "10만 이상~50만 미만", "500000_or_more": "50만 이상",
        ],
        "durationBucket": [
            "single_sample": "단일 반영", "under_5m": "5분 미만", "5m_to_15m": "5분 이상~15분 미만",
            "15m_to_1h": "15분 이상~1시간 미만", "1h_to_3h": "1시간 이상~3시간 미만", "3h_or_more": "3시간 이상",
        ],
        "desktopContribution": [
            "token_only": "토큰만", "mostly_token": "토큰 위주", "mixed": "혼합",
            "mostly_desktop": "데스크톱 위주", "desktop_only": "데스크톱만", "unknown": "알 수 없음",
        ],
        "facility": ["heal": "회복", "shop": "상점", "drinks": "자판기", "pc": "PC", "tv": "TV", "trade": "교환 코너",
                     "battle": "대전 코너", "exchange": "BP 교환소", "guide": "손님"],
        "item": ["open": "게임 열기", "pin": "펫 고정", "mini": "미니 펫", "name": "이름 표시", "experience": "경험치 표시",
                 "larger": "크게", "smaller": "작게", "github": "GitHub 프로필 펫", "quit": "종료"],
        "from": ["pet": "펫 우클릭", "page": "펫 메뉴", "menuBar": "메뉴 막대"],
        "shownFrom": ["entrance": "배틀 등장", "idle": "명령 대기", "page": "앞 대사 페이지"],
        "kind": ["levelUp": "레벨업", "moveLearning": "기술 습득", "evolution": "진화"],
        "battleKind": ["wild": "야생", "gym": "관장전", "trainer": "트레이너전"],
        "battlePhase": [
            "entrance": "배틀 등장", "trainer": "트레이너 등장·퇴장", "weather": "날씨", "confusion": "혼란",
            "residual": "턴 종료 피해·회복", "battleExit": "배틀 화면 닫기", "defeat": "패배", "recall": "포켓몬 불러들이기",
            "sendOut": "포켓몬 내보내기", "forcedExit": "포켓몬 강제 퇴장", "capture": "포획", "faint": "기절",
            "statChange": "능력 변화", "experience": "경험치", "move": "기술·HP 변화", "remote": "온라인 배틀",
        ],
        "panelVisibility": ["visible": "보임", "covered": "가려짐", "closed": "닫힘"],
        "boss": ["green": "그린", "red": "레드"],
        "badge": ["boulder": "1 그레이배지(웅)", "cascade": "2 블루배지(이슬)", "thunder": "3 오렌지배지(마티스)",
                  "rainbow": "4 레인보우배지(민화)", "soul": "5 핑크배지(독수)", "marsh": "6 골드배지(초련)",
                  "volcano": "7 크림슨배지(강연)", "earth": "8 그린배지(비주기)"],
        "outcome": ["won": "승리", "lost": "패배", "captured": "포획", "fled": "도주", "forfeited": "기권"],
        "actionKind": ["battle": "전투", "manage": "관리", "gym": "관장", "panel": "패널 열기"],
        "command": commands,
        "surface": surfaces,
        "panel": surfaces,
        "result": failures.merging(["ok": "성공", "recoveredFromBackup": "백업에서 복구", "blocked": "열 수 없음"]) { $1 },
        "reason": failures.merging(["rejected": "명령 거부", "timeout": "시간 초과", "copy": "복사 실패", "signature": "서명 불일치",
                                    "existingNewer": "다른 앱이 이미 있음", "launch": "재실행 실패", "save": "저장 실패"]) { $1 },
        "profileOrigin": ["newAdventure": "새 모험", "existingSave": "기존 세이브"],
        "environment": ["development": "개발", "production": "운영"],
        "loginItemStatus": ["enabled": "등록됨", "requiresApproval": "승인 필요", "failed": "실패"],
        "quitReason": ["menu": "메뉴", "shortcut": "⌘Q", "systemShutdown": "시스템 종료", "update": "업데이트",
                       "dataReset": "데이터 초기화", "other": "기타"],
        "githubPetStatus": ["none": "연결 안 함", "connected": "연결만 함", "paused": "자동 반영 꺼짐", "published": "사용 중"],
        "trigger": ["manual": "직접", "automatic": "자동", "remove": "제거"],
        "connectFailure": ["expired": "코드 만료", "denied": "거절", "network": "네트워크·응답 오류"],
        "publishFailure": ["forbidden": "쓰기 거부", "conflict": "충돌", "http": "HTTP 오류", "network": "네트워크·응답 오류"],
        "setupNeed": ["profileRepo": "프로필 저장소 없음", "install": "GitHub 앱 설치 필요"],
        "removedFrom": ["app": "앱에서 제거", "disconnect": "연결 해제하며 제거", "readme": "README에서 직접 삭제"],
        "disconnectReason": ["user": "직접 해제", "expired": "인증 만료·취소"],
        "autoPublishReason": ["user": "직접", "anotherMac": "다른 Mac에서 연결"],
        "notice": ["30m": "30분 뒤", "1d": "다음 날"],
        "failedStage": ["checking": "확인", "downloading": "다운로드", "validating": "검증",
                        "extracting": "압축 해제", "preparing": "저장 준비", "installing": "설치"],
    ]

    /// Values without a label (IDs, unknown codes) are sent unchanged.
    static func korean(property: String, value: String) -> String {
        byProperty[property]?[value] ?? value
    }
}
