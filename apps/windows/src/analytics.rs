//! Product analytics (docs/specs/2026-12-14-windows-analytics.md): the same Mixpanel events, properties and
//! Korean values as the macOS app (`AnalyticsEvent`, `AnalyticsValueLabel`, `MixpanelAnalyticsRecorder`), told
//! apart by `$os = Windows`. This part builds events and payloads and keeps the queue; the shell's worker sends.
//! Only scalar values leave the PC: never logs, paths, nicknames, save JSON or Pokémon IDs.

pub mod battle_timeout;
pub mod display;
pub mod token_growth;
pub mod transition;

#[cfg(test)]
mod tests;

use serde::{Deserialize, Serialize};
use serde_json::{Map, Value as Json, json};

pub const METRIC_DEFINITION_VERSION: i64 = 1;
/// macOS `MixpanelAnalyticsRecorder.eventSchemaVersion`: 5 adds the pet settings to every event, 7 `githubPetStatus`.
pub const EVENT_SCHEMA_VERSION: i64 = 9;
/// What the device properties say this is; macOS's Mixpanel SDK sends `macOS` and `swift`.
pub const OS: &str = "Windows";
pub const LIB: &str = "pokeailday-windows";
/// D3: the queue's bound, and Mixpanel's `/track` refuses events older than five days.
pub const MAX_QUEUED: usize = 2_000;
pub const MAX_AGE_MS: i64 = 5 * 86_400_000;
pub const BATCH: usize = 50;
/// D5: an event more than five minutes before the latest one is marked `clockAnomaly`.
const ALLOWED_BACKWARD_SKEW_MS: i64 = 5 * 60_000;

#[derive(Clone, Debug, PartialEq)]
pub enum Value {
    Str(String),
    Int(i64),
    Bool(bool),
}

impl From<&str> for Value {
    fn from(text: &str) -> Self {
        Value::Str(text.to_owned())
    }
}

impl From<String> for Value {
    fn from(text: String) -> Self {
        Value::Str(text)
    }
}

impl From<i64> for Value {
    fn from(number: i64) -> Self {
        Value::Int(number)
    }
}

impl From<u32> for Value {
    fn from(number: u32) -> Self {
        Value::Int(i64::from(number))
    }
}

impl From<bool> for Value {
    fn from(flag: bool) -> Self {
        Value::Bool(flag)
    }
}

/// One event (`AnalyticsEvent`): `id` goes out as `$insert_id`, so a resend is deduplicated.
#[derive(Clone, Debug, PartialEq)]
pub struct Event {
    pub name: &'static str,
    pub properties: Vec<(&'static str, Value)>,
    pub id: String,
    /// Unix milliseconds of the occurrence, kept across queueing.
    pub time_ms: i64,
}

impl Event {
    pub fn new(name: &'static str, properties: Vec<(&'static str, Value)>) -> Event {
        Event {
            name,
            properties,
            id: new_uuid(),
            time_ms: now_ms(),
        }
    }

    pub fn property(&self, key: &str) -> Option<&Value> {
        self.properties
            .iter()
            .find(|(k, _)| *k == key)
            .map(|(_, v)| v)
    }
}

pub fn now_ms() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| d.as_millis() as i64)
}

/// A random-enough version 4 UUID, upper case like `UUID().uuidString` (not a secret): std's randomly seeded hasher.
pub fn new_uuid() -> String {
    use std::hash::{BuildHasher, Hasher};
    let mut bytes = [0u8; 16];
    for (i, chunk) in bytes.chunks_mut(8).enumerate() {
        let mut hasher = std::collections::hash_map::RandomState::new().build_hasher();
        hasher.write_u128(
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .map_or(0, |d| d.as_nanos()),
        );
        hasher.write_usize(i);
        chunk.copy_from_slice(&hasher.finish().to_le_bytes());
    }
    bytes[6] = (bytes[6] & 0x0F) | 0x40;
    bytes[8] = (bytes[8] & 0x3F) | 0x80;
    let hex: String = bytes.iter().map(|b| format!("{b:02X}")).collect();
    format!(
        "{}-{}-{}-{}-{}",
        &hex[0..8],
        &hex[8..12],
        &hex[12..16],
        &hex[16..20],
        &hex[20..32]
    )
}

/// `AnalyticsProfile`: the pseudonymous ID the events go under.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Profile {
    pub id: String,
    /// `newAdventure` or `existingSave`.
    pub origin: String,
}

/// `AnalyticsMilestone`: a change waiting for its first display.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Milestone {
    pub key: String,
    pub id: String,
}

/// What the save keeps for analytics (`analyticsProfile`, `analyticsMilestones`, `WildEncounter.analyticsID`, the
/// token growth summaries). Game rules never read it; it survives the backup like the rest of the save.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct State {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub profile: Option<Profile>,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub milestones: Vec<Milestone>,
    /// The waiting wild Pokémon's ID on this PC and its analytics ID (`WildEncounter.analyticsID`).
    #[serde(skip_serializing_if = "Option::is_none")]
    pub encounter: Option<(String, String)>,
    /// `starterPokemonID`: the first Pokémon picked (the lead when analytics arrived, for older saves).
    #[serde(skip_serializing_if = "Option::is_none")]
    pub starter: Option<String>,
    /// Gym badges already reported as `gym_badge_earned` (macOS keeps them per install in UserDefaults).
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub reported_badges: Vec<String>,
    /// Bosses already reported as `boss_cleared` (macOS `analytics-reported-boss-clears`, per install there).
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub reported_bosses: Vec<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub daily: Option<token_growth::Daily>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub windows: Option<token_growth::Windows>,
}

/// `maximumAnalyticsMilestones`.
pub const MAX_MILESTONES: usize = 100;
pub const FIRST_UI_KEY: &str = "firstUI";

impl State {
    /// `assignAnalyticsProfileIfNeeded`: once, `newAdventure` before the first starter. True when it assigned one;
    /// a new adventure also waits for its first UI.
    pub fn assign_profile(&mut self, has_pokemon: bool, lead: Option<&str>) -> bool {
        if self.profile.is_some() {
            return false;
        }
        let origin = if has_pokemon {
            "existingSave"
        } else {
            "newAdventure"
        };
        self.profile = Some(Profile {
            id: new_uuid(),
            origin: origin.to_owned(),
        });
        if has_pokemon {
            self.starter = lead.map(str::to_owned);
        } else {
            self.register(FIRST_UI_KEY, None);
        }
        true
    }

    pub fn first_ui_pending(&self) -> bool {
        self.milestone_id(FIRST_UI_KEY).is_some()
    }

    pub fn milestone_id(&self, key: &str) -> Option<&str> {
        self.milestones
            .iter()
            .find(|m| m.key == key)
            .map(|m| m.id.as_str())
    }

    /// `registerAnalyticsMilestone`: a new ID, or None when the key is already kept. The oldest go past 100.
    pub fn register(&mut self, key: &str, id: Option<String>) -> Option<String> {
        if self.milestone_id(key).is_some() {
            return None;
        }
        let id = id.unwrap_or_else(new_uuid);
        self.milestones.push(Milestone {
            key: key.to_owned(),
            id: id.clone(),
        });
        let extra = self.milestones.len().saturating_sub(MAX_MILESTONES);
        self.milestones.drain(..extra);
        Some(id)
    }

    /// `consumeAnalyticsMilestone`: the ID the first time, then forgotten.
    pub fn consume(&mut self, key: &str) -> Option<String> {
        let index = self.milestones.iter().position(|m| m.key == key)?;
        Some(self.milestones.remove(index).id)
    }
}

/// `AnalyticsValueLabel.korean`: the Korean value Mixpanel shows; IDs, numbers and unknown codes go unchanged.
pub fn korean(property: &str, value: &str) -> String {
    let failures: &[(&str, &str)] = &[
        ("encodeFailed", "인코딩 실패"),
        ("writeFailed", "쓰기 실패"),
        ("unsupportedVersion", "지원하지 않는 버전"),
    ];
    let commands: &[(&str, &str)] = &[
        ("startBattle", "전투 시작"),
        ("strike", "공격"),
        ("capture", "포획 시도"),
        ("runAway", "도망"),
        ("switchGym", "교체"),
        ("resolveVictory", "승리 후 처리"),
        ("useItem", "아이템 사용"),
        ("purchase", "구매"),
        ("rest", "휴식"),
        ("chooseActive", "대표 포켓몬 변경"),
        ("release", "놓아주기"),
        ("startGym", "관장 도전"),
        ("forfeitGym", "관장전 포기"),
        ("learnMove", "기술 배우기"),
        ("acceptEvolution", "진화 수락"),
        ("cancelEvolution", "진화 취소"),
    ];
    let surfaces: &[(&str, &str)] = &[
        ("status", "상태"),
        ("party", "파티"),
        ("summary", "포켓몬 요약"),
        ("battle", "배틀"),
        ("bag", "가방"),
        ("store", "상점"),
        ("badges", "배지"),
        ("account", "저장·설정"),
        ("evolution", "진화 연출"),
    ];
    let table: &[(&str, &str)] = match property {
        "source" => &[("activity", "활동"), ("command", "명령")],
        "growthSource" => &[("token", "토큰"), ("battle", "배틀"), ("other", "기타")],
        "tokenUsageBucket" => &[
            ("under_10000", "1만 미만"),
            ("10000_to_39999", "1만 이상~4만 미만"),
            ("40000_to_99999", "4만 이상~10만 미만"),
            ("100000_to_499999", "10만 이상~50만 미만"),
            ("500000_or_more", "50만 이상"),
        ],
        "durationBucket" => &[
            ("single_sample", "단일 반영"),
            ("under_5m", "5분 미만"),
            ("5m_to_15m", "5분 이상~15분 미만"),
            ("15m_to_1h", "15분 이상~1시간 미만"),
            ("1h_to_3h", "1시간 이상~3시간 미만"),
            ("3h_or_more", "3시간 이상"),
        ],
        "desktopContribution" => &[
            ("token_only", "토큰만"),
            ("mostly_token", "토큰 위주"),
            ("mixed", "혼합"),
            ("mostly_desktop", "데스크톱 위주"),
            ("desktop_only", "데스크톱만"),
            ("unknown", "알 수 없음"),
        ],
        "facility" => &[
            ("heal", "회복"),
            ("shop", "상점"),
            ("drinks", "자판기"),
            ("pc", "PC"),
            ("tv", "TV"),
            ("trade", "교환 코너"),
            ("battle", "대전 코너"),
            ("exchange", "BP 교환소"),
            ("guide", "손님"),
        ],
        "item" => &[
            ("open", "게임 열기"),
            ("pin", "펫 고정"),
            ("mini", "미니 펫"),
            ("name", "이름 표시"),
            ("experience", "경험치 표시"),
            ("larger", "크게"),
            ("smaller", "작게"),
            ("github", "GitHub 프로필 펫"),
            ("quit", "종료"),
        ],
        // Windows sends `menuBar` for the tray icon's menu, macOS's menu bar icon's counterpart.
        "from" => &[
            ("pet", "펫 우클릭"),
            ("page", "펫 메뉴"),
            ("menuBar", "메뉴 막대"),
        ],
        "shownFrom" => &[
            ("entrance", "배틀 등장"),
            ("idle", "명령 대기"),
            ("page", "앞 대사 페이지"),
        ],
        "kind" => &[
            ("levelUp", "레벨업"),
            ("moveLearning", "기술 습득"),
            ("evolution", "진화"),
        ],
        "battleKind" => &[
            ("wild", "야생"),
            ("gym", "관장전"),
            ("trainer", "트레이너전"),
        ],
        "boss" => &[("green", "그린"), ("red", "레드")],
        "badge" => &[
            ("boulder", "1 그레이배지(웅)"),
            ("cascade", "2 블루배지(이슬)"),
            ("thunder", "3 오렌지배지(마티스)"),
            ("rainbow", "4 레인보우배지(민화)"),
            ("soul", "5 핑크배지(독수)"),
            ("marsh", "6 골드배지(초련)"),
            ("volcano", "7 크림슨배지(강연)"),
            ("earth", "8 그린배지(비주기)"),
        ],
        "outcome" => &[
            ("won", "승리"),
            ("lost", "패배"),
            ("captured", "포획"),
            ("fled", "도주"),
            ("forfeited", "기권"),
        ],
        "actionKind" => &[
            ("battle", "전투"),
            ("manage", "관리"),
            ("gym", "관장"),
            ("panel", "패널 열기"),
        ],
        "panelVisibility" => &[("visible", "보임")],
        "battlePhase" => &[
            ("entrance", "배틀 등장"),
            ("trainer", "트레이너 등장·퇴장"),
            ("weather", "날씨"),
            ("confusion", "혼란"),
            ("residual", "턴 종료 피해·회복"),
            ("battleExit", "배틀 화면 닫기"),
            ("defeat", "패배"),
            ("recall", "포켓몬 불러들이기"),
            ("sendOut", "포켓몬 내보내기"),
            ("forcedExit", "포켓몬 강제 퇴장"),
            ("capture", "포획"),
            ("faint", "기절"),
            ("statChange", "능력 변화"),
            ("experience", "경험치"),
            ("move", "기술·HP 변화"),
        ],
        "command" => commands,
        "surface" | "panel" => surfaces,
        "result" => &[
            ("ok", "성공"),
            ("recoveredFromBackup", "백업에서 복구"),
            ("blocked", "열 수 없음"),
        ],
        "reason" => &[
            ("rejected", "명령 거부"),
            ("timeout", "시간 초과"),
            ("copy", "복사 실패"),
            ("signature", "서명 불일치"),
            ("existingNewer", "다른 앱이 이미 있음"),
            ("launch", "재실행 실패"),
            ("save", "저장 실패"),
        ],
        "profileOrigin" => &[("newAdventure", "새 모험"), ("existingSave", "기존 세이브")],
        "environment" => &[("development", "개발"), ("production", "운영")],
        "loginItemStatus" => &[
            ("enabled", "등록됨"),
            ("requiresApproval", "승인 필요"),
            ("failed", "실패"),
        ],
        GITHUB_STATUS_KEY => &[
            ("none", "연결 안 함"),
            ("connected", "연결만 함"),
            ("paused", "자동 반영 꺼짐"),
            ("published", "사용 중"),
        ],
        "trigger" => &[
            ("manual", "직접"),
            ("automatic", "자동"),
            ("remove", "제거"),
        ],
        "connectFailure" => &[
            ("expired", "코드 만료"),
            ("denied", "거절"),
            ("network", "네트워크·응답 오류"),
        ],
        "publishFailure" => &[
            ("forbidden", "쓰기 거부"),
            ("conflict", "충돌"),
            ("http", "HTTP 오류"),
            ("network", "네트워크·응답 오류"),
        ],
        "setupNeed" => &[
            ("profileRepo", "프로필 저장소 없음"),
            ("install", "GitHub 앱 설치 필요"),
        ],
        "removedFrom" => &[
            ("app", "앱에서 제거"),
            ("disconnect", "연결 해제하며 제거"),
            ("readme", "README에서 직접 삭제"),
        ],
        "disconnectReason" => &[("user", "직접 해제"), ("expired", "인증 만료·취소")],
        // One value for both apps, so the report has one row.
        "autoPublishReason" => &[("user", "직접"), ("anotherMac", "다른 Mac에서 연결")],
        "failedStage" => &[
            ("checking", "확인"),
            ("downloading", "다운로드"),
            ("validating", "검증"),
            ("extracting", "압축 해제"),
            ("preparing", "저장 준비"),
            ("installing", "설치"),
        ],
        _ => &[],
    };
    let in_failures = matches!(property, "result" | "reason");
    table
        .iter()
        .chain(failures.iter().filter(|_| in_failures))
        .find(|(code, _)| *code == value)
        .map_or_else(|| value.to_owned(), |(_, label)| (*label).to_owned())
}

/// Where the GitHub profile pet stands, sent with the pet settings (spec 2026-12-23-github-pet-analytics).
const GITHUB_STATUS_KEY: &str = "githubPetStatus";

/// The pet settings in use now, sent with every event as super properties and kept on the profile
/// (docs/specs/2026-12-17-pet-settings-analytics.md). Only these five values; never the place, size or species.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct PetSettings {
    pub scale_percent: i64,
    pub pinned: bool,
    pub mini: bool,
    pub shows_name: bool,
    pub shows_experience: bool,
}

impl PetSettings {
    pub const KEYS: [&'static str; 5] = [
        "petScalePercent",
        "petPinned",
        "petMini",
        "petShowsName",
        "petShowsExperience",
    ];

    /// `AnalyticsEvent.petSettings(in:)` from the saved display settings.
    pub fn of(display: &crate::save::Display) -> PetSettings {
        PetSettings {
            scale_percent: (display.scale() * 100.0).round() as i64,
            pinned: display.pinned,
            mini: display.mini,
            shows_name: display.shows_name,
            shows_experience: display.shows_experience,
        }
    }

    fn values(&self) -> [Json; 5] {
        [
            json!(self.scale_percent),
            json!(self.pinned),
            json!(self.mini),
            json!(self.shows_name),
            json!(self.shows_experience),
        ]
    }
}

/// What every event carries besides its own properties (the SDK's device properties and the super properties).
#[derive(Clone, Debug, PartialEq)]
pub struct Context {
    pub token: String,
    pub device_id: String,
    /// The profile ID once known (`identify`); the device ID until then, as the SDK does.
    pub distinct_id: Option<String>,
    /// `development` or `production`.
    pub environment: &'static str,
    pub qa: bool,
    /// The Windows build, e.g. `10.0.22631`.
    pub os_version: String,
    pub app_version: String,
    pub profile_origin: Option<String>,
    /// The pet settings as last registered; None until the app sends them.
    pub pet: Option<PetSettings>,
    /// `githubPetStatus`: none, connected, paused or published.
    pub github: &'static str,
}

impl Context {
    fn distinct(&self) -> String {
        self.distinct_id
            .clone()
            .unwrap_or_else(|| format!("$device:{}", self.device_id))
    }

    /// One `/track` entry, as `MixpanelAnalyticsRecorder.record` and the SDK would build it.
    pub fn track(&self, event: &Event, clock_anomaly: bool) -> Json {
        let mut p = Map::new();
        for (key, value) in &event.properties {
            let value = match value {
                Value::Str(text) => Json::from(korean(key, text)),
                Value::Int(number) => Json::from(*number),
                Value::Bool(flag) => Json::from(*flag),
            };
            p.insert((*key).to_owned(), value);
        }
        p.insert("token".into(), json!(self.token));
        p.insert("distinct_id".into(), json!(self.distinct()));
        p.insert("$device_id".into(), json!(self.device_id));
        p.insert("$insert_id".into(), json!(event.id));
        p.insert("time".into(), json!(event.time_ms));
        p.insert("$os".into(), json!(OS));
        p.insert("$os_version".into(), json!(self.os_version));
        p.insert("$app_version_string".into(), json!(self.app_version));
        p.insert("mp_lib".into(), json!(LIB));
        p.insert("$lib_version".into(), json!(self.app_version));
        p.insert(
            "environment".into(),
            json!(korean("environment", self.environment)),
        );
        p.insert(
            "traffic_type".into(),
            json!(if self.qa { "qa" } else { self.environment }),
        );
        p.insert(
            "metricDefinitionVersion".into(),
            json!(METRIC_DEFINITION_VERSION),
        );
        p.insert("eventSchemaVersion".into(), json!(EVENT_SCHEMA_VERSION));
        if let Some(origin) = &self.profile_origin {
            p.insert(
                "profileOrigin".into(),
                json!(korean("profileOrigin", origin)),
            );
        }
        // Growth summaries come for a past period whose settings are unknown, so they go out empty.
        if !checks_clock(event.name) {
            for key in PetSettings::KEYS {
                p.insert(key.into(), Json::Null);
            }
            p.insert(GITHUB_STATUS_KEY.into(), Json::Null);
        } else if let Some(pet) = &self.pet {
            for (key, value) in PetSettings::KEYS.into_iter().zip(pet.values()) {
                p.insert(key.into(), value);
            }
            p.insert(GITHUB_STATUS_KEY.into(), self.github_status());
        }
        if clock_anomaly {
            p.insert("clockAnomaly".into(), json!(true));
        }
        json!({ "event": event.name, "properties": p })
    }

    fn github_status(&self) -> Json {
        json!(korean(GITHUB_STATUS_KEY, self.github))
    }

    /// `people.set` of the pet settings: the profile keeps the last ones used.
    pub fn set_pet(&self, pet: &PetSettings) -> Json {
        let mut values: Map<String, Json> = PetSettings::KEYS
            .into_iter()
            .map(String::from)
            .zip(pet.values())
            .collect();
        values.insert(GITHUB_STATUS_KEY.into(), self.github_status());
        json!({
            "$token": self.token,
            "$distinct_id": self.distinct(),
            "$set": values,
        })
    }

    /// `people.setOnce(["profileOrigin": …])` for the identified profile.
    pub fn set_once(&self, origin: &str) -> Json {
        json!({
            "$token": self.token,
            "$distinct_id": self.distinct(),
            "$set_once": { "profileOrigin": korean("profileOrigin", origin) },
        })
    }
}

/// Growth summaries keep the completed period's time, so they skip the clock check (macOS does the same).
pub fn checks_clock(name: &str) -> bool {
    name != "token_growth_daily" && name != "token_growth_window"
}

/// `AnalyticsClockCheck`: true when `time` runs more than five minutes behind the latest event seen.
pub fn clock_anomaly(last: &mut Option<i64>, time: i64) -> bool {
    let anomalous = last.is_some_and(|l| l - time > ALLOWED_BACKWARD_SKEW_MS);
    *last = Some(last.map_or(time, |l| l.max(time)));
    anomalous
}

/// `/track` or `/engage`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Endpoint {
    Track,
    Engage,
}

impl Endpoint {
    pub fn path(self) -> &'static str {
        match self {
            Endpoint::Track => "/track?ip=1",
            Endpoint::Engage => "/engage?ip=1",
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Queued {
    pub endpoint: Endpoint,
    pub time_ms: i64,
    pub body: Json,
}

/// The waiting payloads, oldest first, kept in a file between launches (the SDK's SQLite queue).
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Queue {
    pub items: Vec<Queued>,
    /// Survives delivery and pruning, even if the separate device file still has an old stamp.
    #[serde(default)]
    last_crash: Option<String>,
}

impl Queue {
    pub fn push_crash(&mut self, event: &Event, context: &Context) -> bool {
        if self.last_crash.as_ref() == Some(&event.id) {
            return false;
        }
        self.push(Queued {
            endpoint: Endpoint::Track,
            time_ms: event.time_ms,
            body: context.track(event, false),
        });
        self.last_crash = Some(event.id.clone());
        true
    }

    /// Adds one payload; the oldest go when the queue is full.
    pub fn push(&mut self, item: Queued) {
        self.items.push(item);
        let extra = self.items.len().saturating_sub(MAX_QUEUED);
        self.items.drain(..extra);
    }

    /// Drops what Mixpanel would refuse as too old; true when something went.
    pub fn prune(&mut self, now_ms: i64) -> bool {
        let before = self.items.len();
        self.items.retain(|q| now_ms - q.time_ms < MAX_AGE_MS);
        self.items.len() != before
    }

    /// The next request: up to 50 payloads of the oldest one's endpoint, and how many of the queue's head they are.
    pub fn batch(&self) -> Option<(Endpoint, Json, usize)> {
        let endpoint = self.items.first()?.endpoint;
        let count = self
            .items
            .iter()
            .take(BATCH)
            .take_while(|q| q.endpoint == endpoint)
            .count();
        let body = Json::Array(self.items[..count].iter().map(|q| q.body.clone()).collect());
        Some((endpoint, body, count))
    }

    /// The request for the head was answered: those payloads are done.
    pub fn delivered(&mut self, count: usize) {
        self.items.drain(..count.min(self.items.len()));
    }
}

/// The per-PC part (`$device_id`, the last event time for D5, the last version for `app_update_completed`).
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Device {
    pub id: String,
    pub last_event_ms: Option<i64>,
    pub last_version: Option<String>,
    pub process: Option<ProcessStamp>,
    pub production_id_rotated: bool,
    pub last_profile: Option<String>,
}

impl Device {
    /// Called before anonymous launch events. Legacy device files have no rotation marker.
    pub fn prepare(&mut self, context: &mut Context) {
        let production = !context.qa && context.environment == "production";
        if self.id.is_empty() || (production && !self.production_id_rotated) {
            self.id = new_uuid();
            self.last_profile = None;
        }
        self.production_id_rotated |= production;
        context.device_id.clone_from(&self.id);
    }

    /// Only future payloads use the new device. The saved profile and queued JSON stay intact.
    pub fn identify(&mut self, context: &mut Context, profile: &Profile) {
        context.profile_origin = Some(profile.origin.clone());
        if context.qa {
            return;
        }
        if context.environment == "production" {
            if self
                .last_profile
                .as_ref()
                .is_some_and(|id| id != &profile.id)
            {
                self.id = new_uuid();
                context.device_id.clone_from(&self.id);
            }
            self.last_profile = Some(profile.id.clone());
        }
        context.distinct_id = Some(profile.id.clone());
    }
}

/// Local correlation only. A PID may be reused, so also require the exact Windows creation FILETIME.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ProcessStamp {
    pub pid: u32,
    pub created: u64,
    pub insert_id: String,
}

impl ProcessStamp {
    pub fn diagnostic(&self, pid: u64, created: u64, code: u64, version: &str) -> Option<Event> {
        if self.pid == 0
            || self.created == 0
            || u64::from(self.pid) != pid
            || self.created != created
            || code == 0
            || !version.bytes().all(|b| b.is_ascii_digit() || b == b'.')
            || version.is_empty()
            || version.len() > 32
        {
            return None;
        }
        let mut event = Event::new(
            "app_crashed",
            vec![
                ("crashVersion", version.into()),
                ("exceptionCode", i64::from(u32::try_from(code).ok()?).into()),
            ],
        );
        event.id.clone_from(&self.insert_id);
        Some(event)
    }
}

/// `AppUpdateAnalytics.launchEvent` and the SDK's `$ae_first_open`/`$ae_updated`: what this launch's version
/// says against the last run's. Updates `device.last_version`.
pub fn launch_events(device: &mut Device, version: &str) -> Vec<Event> {
    let previous = device.last_version.replace(version.to_owned());
    match previous {
        None => vec![Event::new("$ae_first_open", vec![])],
        Some(previous) if crate::update::newer(version, &previous) == Some(true) => vec![
            Event::new("$ae_updated", vec![("$ae_updated_version", version.into())]),
            Event::new(
                "app_update_completed",
                vec![
                    ("fromVersion", previous.into()),
                    ("targetVersion", version.into()),
                    ("inApp", false.into()),
                ],
            ),
        ],
        Some(_) => vec![],
    }
}
