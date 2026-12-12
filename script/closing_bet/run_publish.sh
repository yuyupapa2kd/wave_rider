#!/bin/zsh
# 15:00 종가배팅 보고서 파이프라인: 판정(웨이브라이더) → 노트 작성 → 카드 캡처. 마지막 줄에 요약 JSON을 출력한다.
# 사용: run_publish.sh [--preview]
set -uo pipefail
ROOT=/Users/yuyupapa/Documents/cpb_bot
DOCKER=/usr/local/bin/docker
PY=/opt/homebrew/bin/python3
NODE=/usr/local/bin/node
PREVIEW=${1:-}
DATE=$(TZ=Asia/Seoul /bin/date +%F)
mkdir -p "$ROOT/storage/closing_bet/logs"
LOG="$ROOT/storage/closing_bet/logs/$DATE-publish.log"
cd "$ROOT" || exit 1
echo "=== $(TZ=Asia/Seoul /bin/date '+%F %T') run_publish $PREVIEW" >> "$LOG"

fail() {
  "$PY" -c 'import json,sys; print(json.dumps({"status": "error", "date": sys.argv[1], "stage": sys.argv[2], "message": sys.argv[3], "log": sys.argv[4]}, ensure_ascii=False))' "$DATE" "$1" "$2" "$LOG"
  exit 1
}

args=(-e CLOSING_BET_MODE=final)
[[ "$PREVIEW" == "--preview" ]] && args+=(-e CLOSING_BET_PREVIEW=1)
OUT=$("$DOCKER" compose exec -T "${args[@]}" web bin/rails runner script/closing_bet/screen.rb 2>>"$LOG") || fail screening "$(tail -3 "$LOG" | tr '\n' ' ')"
echo "$OUT" >> "$LOG"
CONTAINER_PATH=$(echo "$OUT" | grep -E '^/rails/storage/closing_bet/.+screening\.json$' | tail -1)
[[ -n "$CONTAINER_PATH" ]] || fail screening "판정 파일 경로를 찾지 못함: $OUT"
SCREENING="$ROOT${CONTAINER_PATH#/rails}"
STATUS=$("$PY" -c 'import json,sys; print(json.load(open(sys.argv[1]))["status"])' "$SCREENING")
if [[ "$STATUS" == "holiday" ]]; then
  "$PY" -c 'import json,sys; print(json.dumps({"status": "holiday", "date": sys.argv[1], "screening": sys.argv[2]}, ensure_ascii=False))' "$DATE" "$SCREENING"
  exit 0
fi

PUB_ARGS=(publish "$SCREENING")
[[ "$PREVIEW" == "--preview" ]] && PUB_ARGS+=(--preview)
PUB=$("$PY" "$ROOT/script/closing_bet/obsidian_writer.py" "${PUB_ARGS[@]}" 2>>"$LOG") || fail write "$(tail -3 "$LOG" | tr '\n' ' ')"
echo "$PUB" >> "$LOG"
IMAGES=$("$PY" -c 'import json,sys; print(json.loads(sys.argv[1])["images_dir"])' "$PUB")
SUFFIX=$("$PY" -c 'import json,sys; print(json.loads(sys.argv[1])["image_suffix"])' "$PUB")

CAP_ARGS=(--date "$DATE" --out "$IMAGES" --suffix "$SUFFIX")
[[ "$PREVIEW" == "--preview" ]] && CAP_ARGS+=(--preview)
CAP=$("$NODE" "$ROOT/script/closing_bet/capture_cards.mjs" "${CAP_ARGS[@]}" 2>>"$LOG")
CAP_EXIT=$?
echo "capture exit=$CAP_EXIT $CAP" >> "$LOG"

"$PY" - "$SCREENING" "$PUB" "$CAP" "$CAP_EXIT" "$LOG" <<'PYEOF'
import json, sys
packet = json.load(open(sys.argv[1]))
pub = json.loads(sys.argv[2])
cap = json.loads(sys.argv[3]) if sys.argv[3].strip().startswith("{") else {}
print(json.dumps({
    "status": packet["status"], "date": packet["trade_date"], "data_date": packet.get("data_date"), "preview": pub["preview"],
    "decision_time": packet["decision_time"], "counts": packet.get("counts"), "report": pub["report"], "notes": pub["notes"],
    "created": pub["created"], "skipped": pub["skipped"], "captured": cap.get("count", 0), "capture_exit": int(sys.argv[4]),
    "errors": packet.get("errors", []), "screening": sys.argv[1], "log": sys.argv[5],
}, ensure_ascii=False))
PYEOF
