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

case "$CMD" in
    status)
        LIMIT="${2:-5}"
        echo "==> Package & SpringBoard"
        python3 "$SSH_TOOL" execl "
            dpkg-query -W -f='package=\${Package} version=\${Version} status=\${Status}\n' 'com.starmoor.smsfilter*' 2>/dev/null || echo 'package=not-installed'
            if killall -0 SpringBoard 2>/dev/null; then
                echo 'SpringBoard=running'
            else
                echo 'SpringBoard=NOT_RUNNING'
            fi
        "
        echo ""
        echo "==> Runtime Snapshot, Config & Recent Logs (smsfilterctl status ${LIMIT})"
        python3 "$SSH_TOOL" exec "smsfilterctl status ${LIMIT}"
        ;;
    selftest)
        echo "==> Running SpringBoard self-test (smsfilterctl selftest)"
        python3 "$SSH_TOOL" exec "smsfilterctl selftest"
        ;;
    selftest-class0)
        echo "==> Running SpringBoard Class 0 self-test (smsfilterctl selftest-class0)"
        python3 "$SSH_TOOL" exec "smsfilterctl selftest-class0"
        ;;
    set)
        if [[ $# -lt 3 ]]; then
            echo "Usage: $0 set <enabled|blockClass0SMS> <on|off>" >&2
            exit 2
        fi
        Q_KEY="${(q)2}"
        Q_VAL="${(q)3}"
        python3 "$SSH_TOOL" exec "smsfilterctl set ${Q_KEY} ${Q_VAL}"
        ;;
    reset-stats)
        echo "==> Resetting SpringBoard runtime stats (smsfilterctl reset-stats)"
        python3 "$SSH_TOOL" exec "smsfilterctl reset-stats"
        ;;
    dryrun)
        if [[ $# -lt 3 ]]; then
            echo "Usage: $0 dryrun <sender> <body>" >&2
            exit 2
        fi
        SENDER="$2"
        shift 2
        BODY="$*"
        # Quote safely for remote zsh
        Q_SENDER="${(q)SENDER}"
        Q_BODY="${(q)BODY}"
        python3 "$SSH_TOOL" exec "smsfilterctl dryrun ${Q_SENDER} ${Q_BODY}"
        ;;
    *)
        echo "Usage: $0 {status [limit]|selftest|selftest-class0|set <key> <on|off>|reset-stats|dryrun <sender> <body>}" >&2
        exit 2
        ;;
esac
