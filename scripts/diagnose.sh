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
            echo "Usage: $0 set <enabled|class0Mode> <on|off|rules|all>" >&2
            exit 2
        fi
        Q_KEY="${(q)2}"
        Q_VAL="${(q)3}"
        python3 "$SSH_TOOL" exec "smsfilterctl set ${Q_KEY} ${Q_VAL}"
        ;;
    add-rule)
        if [[ $# -lt 3 ]]; then
            echo "Usage: $0 add-rule <keywords|senders|allow> <rule>" >&2
            exit 2
        fi
        LIST_NAME="$2"
        shift 2
        RULE="$*"
        Q_LIST="${(q)LIST_NAME}"
        Q_RULE="${(q)RULE}"
        python3 "$SSH_TOOL" exec "smsfilterctl add-rule ${Q_LIST} ${Q_RULE}"
        ;;
    simulate-class0)
        if [[ $# -lt 3 ]]; then
            echo "Usage: $0 simulate-class0 <sender> <body>" >&2
            exit 2
        fi
        SENDER="$2"
        shift 2
        BODY="$*"
        Q_SENDER="${(q)SENDER}"
        Q_BODY="${(q)BODY}"
        python3 "$SSH_TOOL" exec "smsfilterctl simulate-class0 ${Q_SENDER} ${Q_BODY}"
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
        echo "Usage: $0 {status [limit]|selftest|selftest-class0|simulate-class0 <sender> <body>|set <key> <value>|add-rule <list> <rule>|reset-stats|dryrun <sender> <body>}" >&2
        exit 2
        ;;
esac
