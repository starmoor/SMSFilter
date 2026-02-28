#!/bin/zsh
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$DIR/.." && pwd)"
IOS_ROOT="$(cd "$PROJECT_DIR/../.." && pwd)"
SSH_TOOL="$IOS_ROOT/tools/phone-ssh.py"

CMD="${1:-status}"

if [[ ! -f "$SSH_TOOL" ]]; then
    echo "error: phone-ssh.py not found at $SSH_TOOL" >&2
    exit 1
fi

run_remote() {
    python3 "$SSH_TOOL" execl "$1"
}

read_plist_json() {
    local domain="$1"
    run_remote "
        for p in \"/var/mobile/Library/Preferences/${domain}.plist\" \"/rootfs/var/mobile/Library/Preferences/${domain}.plist\"; do
            if [ -f \"\$p\" ]; then
                plutil -convert json -o - \"\$p\" 2>/dev/null || true
                exit 0
            fi
        done
        echo '{}'
    "
}

post_darwin() {
    local name="$1"
    run_remote "
        if command -v notifyutil >/dev/null 2>&1; then
            notifyutil -p '${name}'
        elif [ -x /rootfs/usr/bin/notifyutil ]; then
            /rootfs/usr/bin/notifyutil -p '${name}'
        else
            echo '__NO_NOTIFYUTIL__'
        fi
    "
}

cmd_status() {
    echo "==> Package & SpringBoard"
    run_remote "
        dpkg-query -W -f='package=\${Package} version=\${Version} status=\${Status}\n' 'com.starmoor.smsfilter*' 2>/dev/null || echo 'package=not-installed'
        if killall -0 SpringBoard 2>/dev/null; then
            echo 'SpringBoard=running'
        else
            echo 'SpringBoard=NOT_RUNNING'
        fi
    "

    echo ""
    echo "==> Triggering runtime state snapshot (com.starmoor.smsfilter/dumpState)"
    local notify_out
    notify_out="$(post_darwin "com.starmoor.smsfilter/dumpState")"
    if [[ "$notify_out" == *"__NO_NOTIFYUTIL__"* ]]; then
        echo "warn: notifyutil not found on device; showing last persisted snapshot"
    else
        sleep 0.5
    fi

    echo ""
    echo "==> Runtime Snapshot (com.starmoor.smsfilter.state)"
    read_plist_json "com.starmoor.smsfilter.state" | python3 -m json.tool 2>/dev/null || true

    echo ""
    echo "==> Persisted Config (com.starmoor.smsfilter)"
    read_plist_json "com.starmoor.smsfilter" | python3 -m json.tool 2>/dev/null || true

    echo ""
    echo "==> Recent Intercept Logs (top 5)"
    read_plist_json "com.starmoor.smsfilter.logs" | python3 -c '
import json, sys, datetime
try:
    data = json.load(sys.stdin)
except Exception:
    data = {}
entries = data.get("entries", []) if isinstance(data, dict) else []
print(f"total={len(entries)}")
for item in entries[:5]:
    ts = item.get("timestamp", 0)
    tstr = datetime.datetime.fromtimestamp(ts).strftime("%Y-%m-%d %H:%M:%S") if ts else "-"
    print(f"  - [{tstr}] rule={item.get(\"matchedKeyword\", \"\")} sender={item.get(\"sender\", \"\")} id={item.get(\"id\", \"\")[:8]}")
'
}

cmd_logs() {
    local duration="${2:-10m}"
    echo "==> Unified Logs (subsystem=com.starmoor.smsfilter, last=${duration})"
    run_remote "
        if command -v log >/dev/null 2>&1; then
            log show --style compact --last '${duration}' --info --debug --predicate 'subsystem == \"com.starmoor.smsfilter\"' | tail -n 80
        elif [ -x /rootfs/usr/bin/log ]; then
            /rootfs/usr/bin/log show --style compact --last '${duration}' --info --debug --predicate 'subsystem == \"com.starmoor.smsfilter\"' | tail -n 80
        else
            echo 'log CLI unavailable on device; use status snapshot instead.'
        fi
    "
}

cmd_selftest() {
    echo "==> Capturing baseline intercept log..."
    local before_id
    before_id="$(read_plist_json "com.starmoor.smsfilter.logs" | python3 -c '
import json, sys
try:
    entries = json.load(sys.stdin).get("entries", [])
    print(entries[0].get("id", "") if entries else "")
except Exception:
    print("")
')"

    echo "==> Posting com.starmoor.smsfilter/runSelfTest..."
    local notify_out
    notify_out="$(post_darwin "com.starmoor.smsfilter/runSelfTest")"
    if [[ "$notify_out" == *"__NO_NOTIFYUTIL__"* ]]; then
        echo "FAIL: notifyutil not found on device; trigger self-test from Settings UI instead." >&2
        exit 1
    fi

    sleep 2
    local after_json
    after_json="$(read_plist_json "com.starmoor.smsfilter.logs")"

    python3 - "$before_id" <<'PY' "$after_json"
import json, sys
before_id = sys.argv[1]
raw = sys.argv[2]
try:
    entries = json.loads(raw).get("entries", [])
except Exception:
    entries = []
if entries and entries[0].get("id", "") != before_id:
    top = entries[0]
    print(f"PASS: new log entry recorded -> rule={top.get('matchedKeyword')} sender={top.get('sender')} id={top.get('id', '')[:8]}")
    sys.exit(0)
print("FAIL: no new intercept log recorded within 2s.")
sys.exit(1)
PY
}

case "$CMD" in
    status)
        cmd_status
        ;;
    logs)
        cmd_logs "$@"
        ;;
    selftest)
        cmd_selftest
        ;;
    *)
        echo "Usage: $0 {status|logs [duration]|selftest}" >&2
        exit 2
        ;;
esac
