import unittest
from datetime import date, timedelta

from product_metrics import cohort, plan, render, repeat


END = date(2027, 1, 3)


def flow(key, counts):
    return {"report_name": key, "results": {"steps": {
        "headers": ["step", "count"], "rows": list(enumerate(counts))}}}


class MetricsTests(unittest.TestCase):
    def test_boundaries_and_missing_boolean_guards(self):
        queries = plan(END)
        self.assertEqual(queries["growth24"]["report"]["dateRange"],
                         {"type": "absolute", "from": "2026-12-27", "to": "2027-01-02"})
        for key, q in queries.items():
            report = q["report"]
            self.assertEqual(report["filters"][0]["value"], "qa" if key == "qa" else "production")
            for metric in report["metrics"]:
                filters = metric.get("filters", [])
                for f in filters:
                    if f["type"] == "boolean":
                        self.assertTrue(any(g["propertyName"] == f["propertyName"] and
                                            g["operator"] == "is set" for g in filters))
        self.assertEqual(queries["battle"]["report"]["holdPropertyConstant"][0]["propertyName"],
                         "battleAttemptId")
        self.assertEqual(queries["catch0"]["report"]["metrics"][1]["filters"][1]["operator"], "is set")

    def test_all_weekly_activity_patterns(self):
        # Every non-empty subset of seven days, including seven one-day-only visitors.
        days = [{mask for mask in range(1, 128) if mask & (1 << i)} for i in range(7)]
        def left(i):
            return set().union(*days[:i])
        def right(i):
            return set().union(*days[i+1:])
        self.assertEqual(repeat(127, lambda i: len(left(i)), lambda i: len(right(i)),
                                lambda i: (len(left(i)), len(left(i) & right(i)))), "120/127 (94.5%)")
        with self.assertRaises(ValueError):
            repeat(2, lambda i: 1, lambda i: 1, lambda i: (2, 2))

    def test_mature_pooled_cohort(self):
        rows = [[str(END-timedelta(days=i)), 2, [0]*7+[1]] for i in range(7, 14)]
        rows += [[str(END), 100, [100]], ["$average", 99, [99]*8]]
        table = {"headers": ["date", "first", "counts"], "rows": rows}
        self.assertEqual(cohort(table, END, 7), "7/14 (50.0%)")
        rows.pop(0)
        with self.assertRaises(KeyError):
            cohort(table, END, 7)

    def test_first_value_deduplicates_and_bounds_uncertain_order(self):
        data = {k: flow(k, v) for k, v in [
            ("companion", [4, 2, 2]), ("adventure", [4, 2, 2]), ("both", [4, 2, 2, 2, 2])]}
        self.assertIn("2/4 (50.0%)", "\n".join(render(data, END)))
        data["adventure"] = flow("adventure", [4, 3, 2])
        self.assertIn("2~3/4", "\n".join(render(data, END)))

    def test_qa_uses_only_supplied_denominators_and_separate_os(self):
        data = {"qa": {"report_name": "qa", "results": {
            "B. crash": {"headers": ["breakdown", "value"], "rows": [["macOS", 1]]}}}}
        text = "\n".join(render(data, END, {"macOS": 2, "Windows": 1}))
        self.assertIn("건수 불일치 · 수신 1건 / 예상 2건", text)
        self.assertIn("Windows QA 진단 대조  수신 행 없음", text)
        self.assertNotIn("QA 진단 대조", "\n".join(render(data, END)))

    def test_errors_do_not_leak_or_turn_into_zero(self):
        data = {"qa": {"report_name": "qa", "results": {}},
                "growth1": flow("growth1", [0, 0]),
                "growth6": {"error": "sensitive text"},
                "growth24": dict(flow("growth24", [1, 1]), warnings=["sensitive text"])}
        text = "\n".join(render(data, END))
        for status in ["분모 없음", "수신 행 없음", "조회 실패", "집계 재확인"]:
            self.assertIn(status, text)
        self.assertNotIn("sensitive text", text)


if __name__ == "__main__":
    unittest.main()
