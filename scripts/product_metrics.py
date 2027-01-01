"""Generate read-only Mixpanel run_query inputs and render aggregate responses. No credentials."""
import argparse
import json
import re
import sys
from datetime import date, timedelta


def prop(name, value):
    if isinstance(value, bool):
        return dict(type="boolean", propertyName=name, operator=str(value).lower(), value=value)
    return dict(type="string", propertyName=name, operator="equals", value=value)


def step(event, *filters):
    guarded = []
    for f in filters:
        # Mixpanel can match missing properties when the requested boolean is false.
        if f.get("type") == "boolean":
            guarded.append(dict(type="string", propertyName=f["propertyName"], operator="is set"))
        guarded.append(f)
    return dict(eventName=event, filters=guarded)


def plan(end):
    """end is the last complete project day. Leave a full day for 24h follow-up."""
    queries = {}

    def add(key, kind, start, stop, metrics, traffic="production", **options):
        report = dict(name=key, dateRange=dict(type="absolute", **{"from": str(start), "to": str(stop)}),
                      metrics=metrics, filters=[prop("traffic_type", traffic)], **options)
        queries[key] = dict(project_id=4082636, workspace_id=4579359, report_type=kind, report=report)

    day = timedelta(days=1)
    last = end - day
    first = last - 6 * day
    ui = step("app_first_ui_opened", prop("profileOrigin", "새 모험"))
    active = step("meaningful_action")
    growth = step("growth_applied", prop("source", "활동"))
    feedback = step("growth_feedback_shown")
    result = step("battle_resolved")
    shown = step("battle_result_shown")
    published = step("github_pet_published", prop("newlyShown", True))

    def funnel(key, *steps, hours=24, **options):
        add(key, "funnels", first, last, steps, conversionTime=dict(unit="hour", value=hours), **options)

    funnel("web", step("web_page_viewed"), step("download_clicked"))
    mac_click = step("download_clicked", dict(type="string", propertyName="platform", operator="is not set"))
    funnel("linked", mac_click, step("startup_result", prop("webLinked", True)), ui, step("starter_selected"))
    funnel("startup", step("startup_result", prop("firstUIPending", True)), ui)
    funnel("companion", ui, growth, feedback)
    funnel("adventure", ui, result, shown)
    funnel("both", ui, growth, feedback, result, shown, order="any")
    for hours in (1, 6, 24):
        funnel(f"growth{hours}", growth, feedback, hours=hours)
    schema = dict(type="number", propertyName="eventSchemaVersion", operator="is at least", value=9)
    held = [dict(propertyName="battleAttemptId")]
    tracked = dict(type="string", propertyName="battleAttemptId", operator="is set")
    funnel("battle", step("battle_started", tracked, schema), result, shown,
           holdPropertyConstant=held, countType="total")
    challenge = prop("kantoRematch", False)
    funnel("retry", step("battle_resolved", schema, challenge, prop("outcome", "패배")),
           step("battle_started", schema, challenge),
           holdPropertyConstant=[dict(propertyName="kantoBadgeCount", propertyType="number")])
    for caught in (False, True):
        funnel(f"catch{int(caught)}", step("battle_started", schema, tracked, prop("alreadyCaught", caught)),
               step("meaningful_action", prop("command", "포획 시도"),
                    dict(type="string", propertyName="captureSucceeded", operator="is set")), holdPropertyConstant=held)
    funnel("github", step("github_pet_connect_started"), step("github_pet_connected"), published)
    for key, origin, returned in [
        ("return", ui, active), ("publishedReturn", published, active),
        ("auto", published, step("meaningful_action", prop("githubPetStatus", "사용 중"))),
    ]:
        add(key, "retention", end - 13 * day, end, [origin, returned], retentionUnit="day")

    def counts(key, events, breakdown=None, traffic="production"):
        metrics = [dict(**event, measurement=dict(type="basic", math=math))
                   for event in events for math in ("unique", "total")]
        add(key, "insights", first, last, metrics, traffic,
            breakdowns=[dict(metric=dict(type="property", propertyName=breakdown))] if breakdown else [])

    counts("health", [step("startup_result"), step("app_crashed"), step("battle_blocked")], "$os")
    counts("qa", [step("app_crashed")], "$os", "qa")
    counts("version", [step("app_crashed")], "crashVersion")
    counts("capture", [step("meaningful_action", schema, prop("command", "포획 시도"), prop("captureSucceeded", flag)) for flag in (True, False)])
    counts("badge", [step("battle_resolved", schema, challenge),
                     step("battle_resolved", schema, challenge, prop("outcome", "승리"))],
           "kantoBadgeCount")
    counts("earned", [step("gym_badge_earned", prop("backfilled", False))], "badge")
    # A seven-day follow-up window for badge progression needs an earlier intake week.
    badges = ["1 그레이배지(웅)", "2 블루배지(이슬)", "3 오렌지배지(마티스)", "4 레인보우배지(민화)",
              "5 핑크배지(독수)", "6 골드배지(초련)", "7 크림슨배지(강연)", "8 그린배지(비주기)"]
    for i in range(7):
        add(f"progress{i+1}", "funnels", end - 13 * day, end - 7 * day,
            [step("gym_badge_earned", prop("backfilled", False), prop("badge", name))
             for name in badges[i:i+2]], conversionTime=dict(unit="day", value=7))
    counts("active", [active])
    counts("coverage", [step("startup_result", schema)], "$os")
    counts("downloads", [step("download_clicked")], "platform")

    # A user active only on day d is outside the union of the days before and after d.
    # Both sets are ordered, so a 7-day funnel gives their intersection without user IDs.
    for i in range(7):
        d = first + i * day
        if i:
            add(f"left{i}", "insights", first, d - day, [dict(**active, measurement=dict(type="basic", math="unique"))])
        if i < 6:
            add(f"right{i}", "insights", d + day, last, [dict(**active, measurement=dict(type="basic", math="unique"))])
        if 0 < i < 6:
            def cutoff(op, when):
                return dict(type="datetime", propertyName="$time", operator=op, value=str(when))
            funnel(f"cross{i}", step("meaningful_action", cutoff("was before", d)),
                   step("meaningful_action", cutoff("was since", d + day), cutoff("was before", end)), hours=168)
    return queries


def ratio(n, d):
    if d == 0 and n == 0:
        return "분모 없음"
    if not 0 <= n <= d:
        return "집계 불일치"
    return f"{n}/{d} ({100*n/d:.1f}%)"


def cohort(table, end, lag):
    """Pool daily integer counts only, excluding Mixpanel's average and immature rows."""
    by_date = {r[0]: r for r in table["rows"]}
    numer = denom = 0
    for i in range(7):
        row = by_date[str(end - timedelta(days=lag+i))]
        denom += row[table["headers"].index("first")]
        numer += row[table["headers"].index("counts")][lag]
    return ratio(numer, denom)


def repeat(total, left, right, cross):
    single = 0
    for i in range(7):
        before = left(i) if i else 0
        after = right(i) if i < 6 else 0
        if 0 < i < 6:
            start, both = cross(i)
            if start != before or both > min(before, after):
                raise ValueError("inconsistent boundary")
        else:
            both = 0
        only = total - before - after + both
        if only < 0:
            raise ValueError("inconsistent sets")
        single += only
    return ratio(total - single, total)


def render(data, end, expected_qa=None):
    queries = plan(end)
    lines = [f"프로젝트 날짜 {end-timedelta(days=7)} ~ {end-timedelta(days=1)} · 운영 · 24시간 관찰",
             f"D1 유입 {end-timedelta(days=7)} ~ {end-timedelta(days=1)} · "
             f"D7 및 배지 진행 유입 {end-timedelta(days=13)} ~ {end-timedelta(days=7)}",
             "웹은 탭, 앱은 고유 사용자 기준. 게시 D7은 게시일별 코호트 합산. 미도달은 이탈 확정이 아님."]

    def check_qa(os, expected):
        if expected < 1:
            raise ValueError
        actual = values("qa", 1).get(os)
        if actual is None:
            return f"수신 행 없음 (예상 {expected}건)"
        status = "건수 일치" if actual == expected else "건수 불일치"
        return f"{status} · 수신 {int(actual)}건 / 예상 {expected}건 (운영 포착률 아님)"

    def tables(key):
        if not isinstance(data.get(key), dict) or "results" not in data[key]:
            raise ConnectionError
        reply = data[key]
        if reply.get("report_name") != key or reply.get("warnings"):
            raise ValueError
        if not reply["results"]:
            raise LookupError
        return reply["results"]

    def table(key):
        only, = tables(key).values()
        return only

    def funnel(key):
        t = table(key)
        counts = [row[t["headers"].index("count")] for row in t["rows"]]
        if len(counts) != len(queries[key]["report"]["metrics"]) or any(type(n) is not int for n in counts):
            raise ValueError
        if any(n < 0 for n in counts) or counts != sorted(counts, reverse=True):
            raise ValueError
        return counts

    def scalar(key):
        t = table(key)
        if t["headers"] != ["value"] or len(t["rows"]) != 1:
            raise ValueError
        return t["rows"][0][0]

    def emit(title, fn):
        try:
            value = fn()
        except ConnectionError:
            value = "조회 실패 또는 미실행"
        except LookupError as error:
            value = "수신 행 없음" if type(error) is LookupError else "집계 불완전"
        except (TypeError, ValueError):
            value = "집계 재확인 필요"
        lines.append(f"- {title}  {value}")

    def first_value():
        c, a, b = map(funnel, ("companion", "adventure", "both"))
        if len({c[0], a[0], b[0]}) != 1:
            raise ValueError
        # Any-order overlap is an upper bound. Do not assume each path's internal order.
        low = max(c[-1], a[-1], c[-1]+a[-1]-b[-1])
        # A member of the any-order intersection can fail either ordered path only
        # among users who reached its first event and missed the second.
        at_least = max(0, b[-1] - (c[1]-c[-1]) - (a[1]-a[-1]))
        high = min(c[0], c[-1]+a[-1]-at_least)
        if low > high:
            raise ValueError
        return ratio(low, c[0]) if low == high else f"{low}~{high}/{c[0]} (경로 중복 순서 미확정)"

    def values(key, index):
        series = tables(key)
        prefix = chr(65 + index) + "."
        metric = next((v for k, v in series.items() if k.startswith(prefix)), None)
        if not metric:
            return {}
        if metric["headers"] not in (["breakdown", "value"], ["value"]):
            raise ValueError
        if any(type(row[-1]) is not int or row[-1] < 0 for row in metric["rows"]):
            raise ValueError
        return {str(row[0]) if len(row) == 2 else "전체": row[-1] for row in metric["rows"]}

    def daily_repeat():
        return repeat(values("active", 0)["전체"], lambda i: scalar(f"left{i}"),
                      lambda i: scalar(f"right{i}"), lambda i: funnel(f"cross{i}"))

    emit("주 2일 이상 활동", daily_repeat)
    emit("첫 가치 24시간", first_value)
    for key, label, lag in [("return", "첫 화면 D1", 1), ("return", "첫 화면 D7", 7),
                            ("publishedReturn", "게시 D7", 7), ("auto", "게시 D7 자동 반영 상태로 활동", 7)]:
        emit(label, lambda: cohort(table(key), end, lag))
    for key, label in [("web", "웹 방문 → 클릭"), ("linked", "클릭 → 연결 시작 → 첫 화면 → 스타팅"),
                       ("startup", "첫 화면 대기 → 표시"), ("companion", "첫 화면 → 활동 성장 → 확인"),
                       ("adventure", "첫 화면 → 전투 종료 → 결과 표시"),
                       *[(f"growth{h}", f"성장 확인 {h}시간") for h in (1, 6, 24)],
                       ("battle", "동일 전투 시작 → 종료 → 표시"), ("retry", "관동 패배 후 같은 단계 재시도"), ("catch0", "미등록 종 포획 시도"),
                       ("catch1", "등록 종 포획 시도"), ("github", "연결 시작 → 승인 → 게시")]:
        def flow():
            counts = funnel(key)
            if not counts[0] and key in {"battle", "retry", "catch0", "catch1", "startup", "linked"}:
                return "대상 분모 없음 · 배포 및 속성 수신 확인 필요"
            unit = {"battle": "건", "web": "탭", "linked": "탭"}.get(key, "명")
            return " → ".join(map(str, counts)) + unit + " · " + ratio(counts[-1], counts[0])
        emit(label, flow)
    # Only render named aggregate categories. Never print identifiers, raw diagnostics or errors.
    def pairs(key, offset=0):
        users, totals = values(key, offset), values(key, offset + 1)
        items = []
        for category in sorted(users.keys() & totals.keys()):
            if category not in {"macOS", "Windows", "windows", "undefined", "전체"}:
                continue
            label = "속성 없음" if category == "undefined" else category
            items.append(f"{label} {int(users[category])}명/{int(totals[category])}건")
        return ", ".join(items) or "수신 행 없음"

    for key, title, offset in [("active", "의미 행동", 0), ("downloads", "다운로드 클릭", 0),
                               ("health", "실행 결과", 0), ("health", "운영 크래시 진단", 2),
                               ("health", "전투 진행 차단", 4), ("qa", "QA 크래시 진단", 0),
                               ("coverage", "스키마 9 이상 시작", 0)]:
        emit(title, lambda: pairs(key, offset))

    for os, expected in (expected_qa or {}).items():
        if os in {"macOS", "Windows"} and expected is not None:
            emit(f"{os} QA 진단 대조", lambda: check_qa(os, expected))

    def captures():
        wins, losses = values("capture", 1), values("capture", 3)
        if not (wins or losses):
            raise LookupError
        n, m = wins.get("전체", 0), losses.get("전체", 0)
        return ratio(n, n + m)

    def stages():
        total, wins = values("badge", 1), values("badge", 3)
        return ", ".join(f"{k}개 보유 {ratio(wins.get(k, 0), total[k])}" for k in sorted(total)
                         if k in "01234567" and len(k) == 1) or "단계 미수신"

    def badges():
        return ", ".join(f"{k[0]}번째 {int(n)}명" for k, n in sorted(values("earned", 0).items())
                         if re.match(r"^[1-8] ", k)) or "배지 미수신"

    def versions():
        return ", ".join(f"{k} {int(n)}건" for k, n in sorted(values("version", 1).items())
                         if re.fullmatch(r"[0-9]+(?:[.][0-9]+){1,3}", k)) or "버전 미수신"

    emit("실제 포획 성공", captures)
    emit("관동 배지 도전 승률", stages)
    emit("소급 제외 신규 배지", badges)
    emit("운영 크래시 발생 버전", versions)
    for i in range(1, 8):
        def progress():
            key = f"progress{i}"
            initial, converted = funnel(key)
            t = table(key)
            seconds = t["rows"][1][t["headers"].index("avg_time_from_start")]
            duration = f" · 전환자 평균 {seconds/3600:.1f}시간" if converted and seconds is not None else ""
            return ratio(converted, initial) + duration
        emit(f"배지 {i} → {i+1} (7일)", progress)
    return lines


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["plan", "report"])
    parser.add_argument("through", type=date.fromisoformat, help="last complete Mixpanel project day")
    parser.add_argument("--qa-macos", type=int, help="known isolated macOS QA diagnostics during the week")
    parser.add_argument("--qa-windows", type=int, help="known isolated Windows QA diagnostics during the week")
    args = parser.parse_args()
    if args.mode == "plan":
        print(json.dumps(plan(args.through), ensure_ascii=False))
    else:
        print("\n".join(render(json.load(sys.stdin), args.through, {"macOS": args.qa_macos, "Windows": args.qa_windows})))
