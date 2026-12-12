#!/bin/zsh
# 장 마감 후 종가배팅 후보의 D+1~D+3 결과를 수집해 Obsidian 후보 노트에 반영한다. 마지막 줄에 요약 JSON.
set -uo pipefail
ROOT=/Users/yuyupapa/Documents/cpb_bot
DOCKER=/usr/local/bin/docker
PY=/opt/homebrew/bin/python3
DATE=$(TZ=Asia/Seoul /bin/date +%F)
mkdir -p "$ROOT/storage/closing_bet/logs"
LOG="$ROOT/storage/closing_bet/logs/$DATE-outcomes.log"
cd "$ROOT" || exit 1
echo "=== $(TZ=Asia/Seoul /bin/date '+%F %T') run_outcomes" >> "$LOG"
OUT=$("$DOCKER" compose exec -T web bin/rails runner script/closing_bet/track.rb 2>>"$LOG")
if [[ $? -ne 0 ]]; then
  echo "{\"status\": \"error\", \"stage\": \"track\", \"log\": \"$LOG\"}"
  exit 1
fi
echo "$OUT" >> "$LOG"
CONTAINER_PATH=$(echo "$OUT" | grep -E '^/rails/storage/closing_bet/outcomes/.+\.json$' | tail -1)
FILE="$ROOT${CONTAINER_PATH#/rails}"
RESULT=$("$PY" "$ROOT/script/closing_bet/obsidian_writer.py" outcomes "$FILE" 2>>"$LOG")
EXIT=$?
echo "$RESULT" >> "$LOG"
"$PY" - "$FILE" "$RESULT" "$EXIT" "$LOG" <<'PYEOF'
import json, sys
data = json.load(open(sys.argv[1]))
result = json.loads(sys.argv[2]) if sys.argv[2].strip().startswith("{") else {}
print(json.dumps({"status": "ok" if int(sys.argv[3]) == 0 and not data.get("errors") else "partial",
                  "items": len(data.get("items", [])), "updated": len(result.get("updated", [])), "missing_notes": result.get("missing", []),
                  "errors": data.get("errors", []), "outcomes": sys.argv[1], "log": sys.argv[4]}, ensure_ascii=False))
PYEOF
