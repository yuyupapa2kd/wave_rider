#!/usr/bin/env python3
"""종가배팅 판정/결과 자료를 Obsidian 노트로 쓴다 (표준 라이브러리만 사용).

  publish  <screening.json> [--preview] [--force]  보고서·후보 노트 생성 (판단 근거는 이후 수정하지 않음)
  check    <YYYY-MM-DD> [--preview]                에이전트 작성 대기 표시가 남았는지 검사
  outcomes <outcomes.json>                         D+1~D+3 결과를 후보 노트 자동 영역과 frontmatter에 반영
  paths    <YYYY-MM-DD> [--preview]                노트·이미지 경로 출력
"""
import argparse
import json
import re
import sys
from datetime import datetime
from pathlib import Path

VAULT = Path("/Users/yuyupapa/Library/Mobile Documents/iCloud~md~obsidian/Documents/yuyupapa")
BASE = VAULT / "01.Project/Trading/종가배팅"
TOKEN = "⟪작성 대기"
AUTO_START = "<!-- AUTO:START — 결과 추적 작업이 이 사이만 갱신합니다 -->"
AUTO_END = "<!-- AUTO:END -->"
WRITER_VERSION = "obsidian-writer-v1"


# ---------- 경로 ----------

def safe(text):
    return re.sub(r'[\\/:*?"<>|#^\[\]]', "", text).strip()


def paths(date, preview=False):
    month = date[:7]
    if preview:
        folder = BASE / "미리보기" / date
        return {"report": folder / f"{date} 종가배팅 후보 (미리보기).md", "notes": folder, "images": folder / "첨부파일",
                "suffix": " (미리보기)", "image_suffix": "_미리보기"}
    return {"report": BASE / "후보" / month / f"{date} 종가배팅 후보.md", "notes": BASE / "종목" / month,
            "images": BASE / "첨부파일" / month, "suffix": "", "image_suffix": ""}


def note_name(date, stock, preview=False):
    return f"{date} {safe(stock['name'])}{paths(date, preview)['suffix']}"


def image_name(date, stock, preview=False):
    return f"{date}_{stock['ticker']}_{safe(stock['name'])}_card{paths(date, preview)['image_suffix']}.png"


# ---------- 형식 ----------

def yaml_value(value):
    if value is None:
        return ""
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return str(round(value, 4)) if isinstance(value, float) else str(value)
    if isinstance(value, list):
        return json.dumps(value, ensure_ascii=False)
    text = str(value)
    if re.fullmatch(r"\d{4}-\d{2}-\d{2}", text):
        return text
    return json.dumps(text, ensure_ascii=False)


def frontmatter(fields):
    return "---\n" + "\n".join(f"{key}: {yaml_value(value)}".rstrip() for key, value in fields.items()) + "\n---\n"


def pct(value, digits=1):
    return "—" if value is None else f"{value:+.{digits}f}%"


def num(value):
    return "—" if value is None else f"{round(value):,}"


def mark(value):
    return {True: "✅", False: "❌"}.get(value, "❔")


def short_date(text):
    return text[5:].replace("-", "/") if text else "—"


def fail_reasons(stock, rules):
    m, c = stock["metrics"], stock["checks"]
    reasons = []
    if not c.get("c1"):
        if m["body_pct"] < rules["body_min_pct"]:
            reasons.append(f"몸통 {m['body_pct']:.1f}%")
        if m["change_pct"] < rules["change_min_pct"]:
            reasons.append(f"등락 {m['change_pct']:+.1f}%")
        if m["prior_high_ratio"] < rules["prior_high_ratio_min"]:
            reasons.append(f"120일 고점 대비 {m['prior_high_ratio'] * 100:.1f}%")
    if not c.get("c2"):
        reasons.append(f"거래대금 {m.get('value_ratio')}배")
    return " · ".join(reasons) or "—"


# ---------- publish ----------

def candidate_fields(packet, stock, preview):
    m, c, f = stock["metrics"], stock["checks"], stock["metrics"].get("flows") or {}
    actor = lambda key, field: (f.get(key) or {}).get(field)
    return {
        "type": "종가배팅후보", "preview": preview, "trade_date": packet["trade_date"], "data_date": m["data_date"],
        "ticker": stock["ticker"], "name": stock["name"], "market": stock["market"], "industry": stock.get("industry"),
        "sector": stock.get("sector"), "theme": f"{TOKEN}:테마⟫", "grade": stock["grade"],
        "checklist_version": packet["checklist_version"], "decision_time": packet["decision_time"],
        "rank_value": stock["rank"], "trade_value_eok": stock["trade_value_eok"], "change_pct": m["change_pct"],
        "prev_close": m["prev_close"], "open": m["open"], "high": m["high"], "low": m["low"], "price": m["price"],
        "body_pct": m["body_pct"], "prior_high_120d": m["prior_high"], "prior_high_date": m["prior_high_date"],
        "prior_high_ratio": m["prior_high_ratio"], "value_avg_eok": m.get("value_avg_eok"), "value_ratio_20d": m.get("value_ratio"),
        "upper_wick_ratio": m["upper_wick_ratio"], "from_high_pct": m.get("from_high_pct"),
        "days_since_high": m["days_since_high"], "drawdown_pct": m["drawdown_pct"],
        "flow_foreign_days": actor("foreign", "buy_days"), "flow_institution_days": actor("institution", "buy_days"),
        "flow_pension_days": actor("pension", "buy_days"), "flow_foreign_sum": actor("foreign", "sum"),
        "flow_institution_sum": actor("institution", "sum"), "flow_pension_sum": actor("pension", "sum"),
        "index_change_pct": stock.get("index_change_pct"), "ma20_disparity": m.get("ma20_disparity"),
        "exec_strength": m.get("exec_strength"), "pm_value_share": m.get("pm_value_share"),
        "c1_prior_high_candle": c.get("c1"), "c2_value_explosion": c.get("c2"), "c3_clean_candle": c.get("c3"),
        "c5_adjustment": c.get("c5"), "c6_smart_money": c.get("c6"), "c7_index_up": c.get("c7"),
        "score": stock.get("score"), "limit_up_at_decision": m.get("limit_up"), "warning": stock.get("warning"),
        "picked": False, "actual_entry_price": None, "actual_exit_price": None, "actual_exit_time": None, "actual_return_pct": None,
        "close_d0": None, "limit_up_close": None, "gap_d1_pct": None, "d1_first5m": None,
        "d1_0905_pct": None, "d1_0915_pct": None, "d1_0930_pct": None, "d1_1000_pct": None,
        "d1_high_pct": None, "d1_high_time": None, "d1_low_pct": None, "d1_close_pct": None,
        "d2_close_pct": None, "d3_close_pct": None, "max_gain_3d_pct": None, "max_loss_3d_pct": None,
        "pattern_d1": None, "pattern_3d": None, "tracking": "대기", "writer": WRITER_VERSION,
        "tags": ["종가배팅후보"] + (["미리보기"] if preview else []),
    }


def candidate_body(packet, stock, preview):
    date, m, c = packet["trade_date"], stock["metrics"], stock["checks"]
    f = m.get("flows") or {}
    flows = "수급 자료 없음" if not f else " · ".join(
        f"{label} {f[key]['buy_days']}/{f['days']}일 ({f[key]['sum']:+,})" for key, label in (("foreign", "외인"), ("institution", "기관"), ("pension", "연기금")))
    report = paths(date, preview)["report"].stem
    decision = datetime.fromisoformat(packet["decision_time"]).strftime("%H:%M:%S")
    extra = [f"체결강도 {m.get('exec_strength') or '—'}", f"14:30 이후 거래대금 비중 {m.get('pm_value_share') or '—'}%",
             f"20일선 이격 {m.get('ma20_disparity') or '—'}%"]
    if m.get("limit_up"):
        extra.append("**판단 시각 상한가 → 종가 매수 체결 불확실**")
    if stock.get("warning"):
        extra.append(f"**{stock['warning']}**")
    return f"""
# {date} {stock['name']} ({stock['ticker']})

> 보고서 [[{report}]] · 기준 [[종가배팅 체크리스트 v1]] · **{stock['grade']} · 보조 {stock.get('score')}/4**

## 판단 근거

*{decision} 판정 자료로 작성했다. 이후 수정하지 않는다 (사후 정보 혼입 방지). 자료 기준일 {m['data_date']}.*

![[{image_name(date, stock, preview)}|480]]

| # | 항목 | 값 | 기준 | 판정 |
|---|---|---|---|---|
| 1 | 전고점 부근 장대양봉 | 몸통 {pct(m['body_pct'])} · 등락 {pct(m['change_pct'])} · 120일 고점 {num(m['prior_high'])}({short_date(m['prior_high_date'])}) 대비 {m['prior_high_ratio'] * 100:.1f}% | 몸통 ≥10%, 등락 ≥10%, 고점 ×0.95↑ | {mark(c.get('c1'))} |
| 2 | 거래대금 폭발 | 통합 {num(m.get('today_value_eok'))}억 ÷ 20일 평균 {num(m.get('value_avg_eok'))}억 = {m.get('value_ratio')}배 (통합 {stock['rank']}위) | ×5↑ | {mark(c.get('c2'))} |
| 3 | 위꼬리 | 비율 {m['upper_wick_ratio']} · 고가 대비 {pct(m.get('from_high_pct'))} | ≤0.15 | {mark(c.get('c3'))} |
| 4 | 테마 | {TOKEN}:테마⟫ | 기입만 (채점 안 함) | — |
| 5 | 기간·가격 조정 | 고점 후 {m['days_since_high']}거래일 · 최저 {pct(m['drawdown_pct'])} | 20거래일↑, −15%↓ | {mark(c.get('c5'))} |
| 6 | 외인·기관·연기금 | {flows} | 한 주체라도 10일 중 6일↑ 순매수 | {mark(c.get('c6'))} |
| 7 | 지수 상승 | {stock['market']} {pct(stock.get('index_change_pct'), 2)} | >0 | {mark(c.get('c7'))} |

- **재료**: {TOKEN}:재료⟫
- **코멘트**: {TOKEN}:코멘트⟫
- **참고**: {' · '.join(extra)}

## 내 판단

- 선택:
- 이유:

## 결과 추적

{AUTO_START}
기준가 = D0 종가 (장 마감 후 자동 기록)

- 추적 대기
{AUTO_END}
"""


def report_text(packet, stocks, preview):
    date = packet["trade_date"]
    rules = packet["rules"]
    p = paths(date, preview)
    indices = {i["name"]: i for i in packet.get("indices", [])}
    formal = [s for s in stocks if s["grade"] == "정식후보"]
    watch = [s for s in stocks if s["grade"] == "관찰군"]
    decision = datetime.fromisoformat(packet["decision_time"]).strftime("%H:%M:%S")
    fields = {
        "type": "종가배팅보고서", "preview": preview, "trade_date": date, "data_date": packet.get("data_date"),
        "decision_time": packet["decision_time"], "checklist_version": packet["checklist_version"],
        "universe": "통합 거래대금 상위 100", "kospi_pct": (indices.get("코스피") or {}).get("change_pct"),
        "kosdaq_pct": (indices.get("코스닥") or {}).get("change_pct"), "formal_count": len(formal), "watch_count": len(watch),
        "top_picks": [], "picked": [], "status": packet["status"], "errors": len(packet.get("errors", [])),
        "writer": WRITER_VERSION, "tags": ["종가배팅보고서"] + (["미리보기"] if preview else []),
    }

    def row(stock):
        m, c, f = stock["metrics"], stock["checks"], stock["metrics"].get("flows") or {}
        days = "·".join(str((f.get(k) or {}).get("buy_days", "—")) for k in ("foreign", "institution", "pension"))
        notes = []
        if m.get("limit_up"):
            notes.append("상한가")
        if stock.get("warning"):
            notes.append(stock["warning"])
        link = f"[[{note_name(date, stock, preview)}\\|{stock['name']}]]"
        return (f"| {link} | {'정식' if stock['grade'] == '정식후보' else '관찰'} | {pct(m['change_pct'])} | {num(stock['trade_value_eok'])}억 ({stock['rank']}) | "
                f"{m.get('value_ratio')} | {m['prior_high_ratio'] * 100:.1f}% | {m['body_pct']:.1f}% | {m['upper_wick_ratio']} | "
                f"{mark(c.get('c5'))} {m['days_since_high']}일 {m['drawdown_pct']:.0f}% | {days} | {mark(c.get('c7'))} | {stock.get('score')}/4 | {' · '.join(notes)} |")

    lines = [frontmatter(fields), f"# {date} 종가배팅 후보 ({decision})", ""]
    if preview:
        lines += ["> **미리보기** — 실제 운영 자료가 아니다. 휴장일 등에 파이프라인을 시험한 출력이며 집계에서 제외된다.", ""]
    market = " · ".join(f"{name} {pct(index.get('change_pct'), 2)}" for name, index in indices.items())
    lines += ["## 요약", "",
              f"- **시장**: {market} ({decision} 기준)",
              f"- **정식 후보 {len(formal)} · 관찰군 {len(watch)}** (통합 거래대금 상위 {packet['counts']['universe']} 중 등락 +{rules['detail_change_min_pct']:.0f}% 이상 {packet['counts']['detailed']}종목 상세 계산)",
              f"- **추천 순위**: {TOKEN}:추천⟫",
              f"- **주의**: {TOKEN}:주의⟫", ""]
    if not stocks:
        lines += ["조건에 맞는 후보가 없다.", ""]
    else:
        lines += ["## 후보 한눈에 보기", "",
                  "| 종목 | 구분 | 등락 | 거래대금 (순위) | 배수 | 120일 고점 대비 | 몸통 | 위꼬리 | 조정 | 수급 일수 (외·기·연) | 지수 | 점수 | 비고 |",
                  "|---|---|---|---|---|---|---|---|---|---|---|---|---|"] + [row(s) for s in stocks] + [""]
        lines += ["## 정식 후보 상세", ""]
        if not formal:
            lines += ["정식 후보 없음.", ""]
        for index, stock in enumerate(formal, 1):
            lines += [f"### {index}. {stock['name']} ({stock['ticker']})", "", f"![[{note_name(date, stock, preview)}#판단 근거]]", ""]
        lines += ["## 관찰군", "", "1·2번 중 일부를 넘지 못했지만 기준에 가까운 종목. 표로만 싣고 카드·결과 추적은 각 노트에 남긴다.", ""]
        if watch:
            lines += ["| 종목 | 미충족 | 점수 | 노트 |", "|---|---|---|---|"]
            lines += [f"| {s['name']} | {fail_reasons(s, rules)} | {s.get('score')}/4 | [[{note_name(date, s, preview)}]] |" for s in watch]
        else:
            lines += ["관찰군 없음."]
        lines += [""]
    errors = packet.get("errors", [])
    lines += ["## 데이터 품질·출처", "",
              f"- 판단 시각 {packet['decision_time']} · 순위 수신 {packet.get('ranking_received_at')} · 완료 {packet.get('completed_at')} · 자료 기준일 {packet.get('data_date')}",
              "- 기준: 순위·거래대금 배수 = 키움 통합(KRX+NXT) · 캔들(1·3·5번) = KRX 정규장 수정주가 일봉 · 수급 = 전일까지 확정치(단위 백만원)",
              f"- 웨이브라이더 화면: http://localhost:3000/closing_bet/{date}{'?preview=1' if preview else ''}",
              f"- 수집 오류 {len(errors)}건" + (": " + " / ".join(errors[:5]) if errors else ""), ""]
    folder = f"{p['notes'].relative_to(VAULT)}"
    lines += ["## 결과 요약", "", "```dataview",
              'TABLE WITHOUT ID file.link AS 종목, grade AS 구분, score AS 점수, gap_d1_pct AS "D+1 시가", d1_high_pct AS "D+1 고가", d1_close_pct AS "D+1 종가", d3_close_pct AS "D+3 종가", pattern_d1 AS 패턴',
              f'FROM "{folder}"',
              'WHERE type = "종가배팅후보" AND trade_date = this.trade_date',
              "SORT grade ASC, score DESC", "```", ""]
    return "\n".join(lines)


def publish(args):
    packet = json.loads(Path(args.screening).read_text())
    preview = args.preview or packet.get("preview", False)
    date = packet["trade_date"]
    p = paths(date, preview)
    result = {"date": date, "preview": preview, "status": packet["status"], "report": None, "notes": [], "created": [], "skipped": []}
    if packet["status"] == "holiday":
        print(json.dumps(result, ensure_ascii=False))
        return 0
    by_ticker = {s["ticker"]: s for s in packet["universe"]}
    stocks = [by_ticker[t] for t in packet.get("candidates", []) if t in by_ticker and by_ticker[t].get("metrics")]
    p["notes"].mkdir(parents=True, exist_ok=True)
    p["report"].parent.mkdir(parents=True, exist_ok=True)
    for stock in stocks:
        path = p["notes"] / f"{note_name(date, stock, preview)}.md"
        result["notes"].append(str(path))
        if path.exists() and not args.force:
            result["skipped"].append(str(path))
            continue
        path.write_text(frontmatter(candidate_fields(packet, stock, preview)) + candidate_body(packet, stock, preview))
        result["created"].append(str(path))
    if p["report"].exists() and not args.force:
        result["skipped"].append(str(p["report"]))
    else:
        p["report"].write_text(report_text(packet, stocks, preview))
    result["report"] = str(p["report"])
    result["images_dir"] = str(p["images"])
    result["image_suffix"] = p["image_suffix"]
    print(json.dumps(result, ensure_ascii=False))
    return 0


# ---------- check ----------

def check(args):
    p = paths(args.date, args.preview)
    files = list(dict.fromkeys([p["report"]] + sorted(p["notes"].glob(f"{args.date} *.md"))))
    missing = []
    for path in files:
        if not path.exists():
            missing.append(f"{path.name}: 파일 없음")
            continue
        text = path.read_text()
        tokens = sorted(set(re.findall(r"⟪작성 대기:[^⟫]*⟫", text)))
        if tokens:
            missing.append(f"{path.name}: {', '.join(tokens)}")
        if not text.startswith("---\n") or "\n---\n" not in text[4:]:
            missing.append(f"{path.name}: frontmatter 형식 오류")
    print(json.dumps({"date": args.date, "files": len(files), "problems": missing}, ensure_ascii=False))
    return 1 if missing else 0


# ---------- outcomes ----------

def update_frontmatter(text, fields):
    end = text.index("\n---\n", 4)
    head, body = text[4:end], text[end:]
    for key, value in fields.items():
        line = f"{key}: {yaml_value(value)}".rstrip()
        pattern = re.compile(rf"^{re.escape(key)}:.*$", re.M)
        if pattern.search(head):
            head = pattern.sub(lambda _: line, head, count=1)
        else:
            head = re.sub(r"^tags:", f"{line}\ntags:", head, count=1, flags=re.M) if re.search(r"^tags:", head, re.M) else head + "\n" + line
    return "---\n" + head + body


def outcome_block(item):
    rows = ["기준가 = D0 종가 " + (f"{num(item.get('close_d0'))}원" if item.get("close_d0") else "(미확정)") + (" (상한가 마감)" if item.get("limit_up_close") else ""), "",
            "| 구분 | 시가 | 고가 | 저가 | 종가 |", "|---|---|---|---|---|"]
    for key, label in (("d1", "D+1"), ("d2", "D+2"), ("d3", "D+3")):
        day = item.get(key)
        if day:
            rows.append(f"| {label} ({short_date(day['date'])}) | {pct(day['open'], 2)} | {pct(day['high'], 2)} | {pct(day['low'], 2)} | {pct(day['close'], 2)} |")
        else:
            rows.append(f"| {label} | | | | |")
    d1 = item.get("d1") or {}
    rows.append("")
    if d1.get("times"):
        times = " · ".join(f"{t} {pct(v, 2)}" for t, v in d1["times"].items())
        rows.append(f"- D+1 장초반: {times} · 첫 5분봉 {d1.get('first5m') or '—'} · 고가 시각 {d1.get('high_time') or '—'}")
    if item.get("pattern_d1"):
        rows.append(f"- 패턴: **{item['pattern_d1']}** · 3일 경로 {item.get('pattern_3d') or '—'}")
    if item.get("exits"):
        rows.append("- 매도 규칙별 결과: " + " · ".join(f"{k} {pct(v, 2)}" for k, v in item["exits"].items()))
    if item.get("actual"):
        a = item["actual"]
        rows.append(f"- 실제 매매 (웨이브라이더 매매일지): 매수 {num(a.get('entry_price'))} → 매도 {num(a.get('exit_price'))} ({a.get('exit_time') or '—'}) = {pct(a.get('return_pct'), 2)}")
    rows.append(f"- 갱신 {item.get('updated_at', '')} · 추적 상태 {item.get('tracking')}")
    return AUTO_START + "\n" + "\n".join(rows) + "\n" + AUTO_END


def outcomes(args):
    data = json.loads(Path(args.outcomes).read_text())
    updated, missing = [], []
    for item in data.get("items", []):
        p = paths(item["trade_date"], False)
        path = p["notes"] / f"{item['trade_date']} {safe(item['name'])}.md"
        if not path.exists():
            missing.append(str(path))
            continue
        text = path.read_text()
        text = update_frontmatter(text, item.get("fields", {}))
        start, end = text.find(AUTO_START), text.find(AUTO_END)
        if start >= 0 and end > start:
            text = text[:start] + outcome_block(item) + text[end + len(AUTO_END):]
        path.write_text(text)
        updated.append(str(path))
    print(json.dumps({"updated": updated, "missing": missing}, ensure_ascii=False))
    return 1 if missing else 0


def show_paths(args):
    p = paths(args.date, args.preview)
    print(json.dumps({k: str(v) for k, v in p.items()}, ensure_ascii=False))
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    a = sub.add_parser("publish"); a.add_argument("screening"); a.add_argument("--preview", action="store_true"); a.add_argument("--force", action="store_true"); a.set_defaults(func=publish)
    b = sub.add_parser("check"); b.add_argument("date"); b.add_argument("--preview", action="store_true"); b.set_defaults(func=check)
    c = sub.add_parser("outcomes"); c.add_argument("outcomes"); c.set_defaults(func=outcomes)
    d = sub.add_parser("paths"); d.add_argument("date"); d.add_argument("--preview", action="store_true"); d.set_defaults(func=show_paths)
    args = parser.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
