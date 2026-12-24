#!/bin/bash
# Shared UI library for system-updater.
#
# Every script must set UI_NAME before sourcing this file:
#
#   UI_NAME="u"
#   source "$HOME/.local/lib/update-ui.sh"
#
# Optional:
#   Define _script_cleanup() in your script to remove temporary files.
#   The library trap will call it automatically on exit.

if [[ -z "${UI_NAME:-}" ]]; then
    echo "Error: UI_NAME must be set before sourcing update-ui.sh" >&2
    exit 1
fi

# -----------------------------------------------------------------------------
# Colours and formatting
# -----------------------------------------------------------------------------

if [[ -t 1 ]]; then
    DIM=$'\033[2m'
    BOLD=$'\033[1m'
    NC=$'\033[0m'
else
    DIM=""
    BOLD=""
    NC=""
fi

LINE="────────────────────────────────────────────────────────────"

# -----------------------------------------------------------------------------
# Spinner
# -----------------------------------------------------------------------------

SPIN=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
SPID=""
SMSG=""

# -----------------------------------------------------------------------------
# Logging
# -----------------------------------------------------------------------------

LOG_DIR="${UPDATE_LOG_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/system-update}"
mkdir -p "$LOG_DIR"

LOG_FILE="$LOG_DIR/${UI_NAME}-$(date +%Y%m%d-%H%M%S).log"
: > "$LOG_FILE"

log() {
    printf '[%s] %s\n' "$(date '+%F %T')" "$*" >> "$LOG_FILE"
}

# -----------------------------------------------------------------------------
# Spinner internals
# -----------------------------------------------------------------------------

_spin_start() {
    SMSG="$1"

    if [[ ! -t 1 ]]; then
        return 0
    fi

    (
        i=0
        while true; do
            printf '\r%s %s' "${SPIN[$i]}" "$SMSG"
            i=$(( (i + 1) % 10 ))
            sleep 0.08
        done
    ) &
    SPID=$!
}

_spin_stop() {
    local state="${1:-ok}"

    if [[ -n "$SPID" ]]; then
        kill "$SPID" 2>/dev/null || true
        wait "$SPID" 2>/dev/null || true
        SPID=""
    fi

    if [[ -t 1 ]]; then
        printf '\r\033[K'
    fi

    case "$state" in
        ok)
            printf '✅ %s\n' "$SMSG"
            ;;
        fail)
            printf '❌ %s\n' "$SMSG"
            ;;
        warn)
            printf '⚠️  %s\n' "$SMSG"
            ;;
    esac
}

# -----------------------------------------------------------------------------
# Cleanup
# -----------------------------------------------------------------------------

_cleanup() {
    if declare -F _script_cleanup >/dev/null 2>&1; then
        _script_cleanup || true
    fi

    if [[ -n "${SPID:-}" ]]; then
        kill "$SPID" 2>/dev/null || true
        wait "$SPID" 2>/dev/null || true
    fi
}

trap _cleanup EXIT

# -----------------------------------------------------------------------------
# Header / footer / messages
# -----------------------------------------------------------------------------

header() {
    printf '\n🚀 %s%s%s\n' "$BOLD" "$*" "$NC"
    printf '%s\n' "$LINE"
}

footer() {
    local elapsed="${1:-0}"

    printf '\n%s\n' "$LINE"

    if (( elapsed > 0 )); then
        printf '🎉 %sAll done%s  ⏱️  %dm %ds\n' \
            "$BOLD" "$NC" $(( elapsed / 60 )) $(( elapsed % 60 ))
    else
        printf '🎉 %sAll done%s\n' "$BOLD" "$NC"
    fi

    printf '\n📄 Log: %s%s%s\n\n' "$DIM" "$LOG_FILE" "$NC"
}

info() {
    printf '%s\n' "$*"
    log "INFO: $*"
}

warn() {
    printf '⚠️  %s\n' "$*"
    log "WARN: $*"
}

# -----------------------------------------------------------------------------
# Steps
# -----------------------------------------------------------------------------

step() {
    local message="$1"
    shift

    log "=== $message ==="
    log "\$ $*"

    _spin_start "$message"

    if "$@" >> "$LOG_FILE" 2>&1; then
        _spin_stop ok
        return 0
    else
        _spin_stop fail
        printf '   📄 Log: %s%s%s\n' "$DIM" "$LOG_FILE" "$NC"
        return 1
    fi
}

step_fn() {
    local message="$1"
    local function_name="$2"
    shift 2

    log "=== $message ==="
    _spin_start "$message"

    if "$function_name" "$@" >> "$LOG_FILE" 2>&1; then
        _spin_stop ok
        return 0
    else
        _spin_stop fail
        printf '   📄 Log: %s%s%s\n' "$DIM" "$LOG_FILE" "$NC"
        return 1
    fi
}

# -----------------------------------------------------------------------------
# Parallel runner
# -----------------------------------------------------------------------------

run_parallel() {
    local title="$1"
    local max_jobs="${2:-3}"
    shift 2

    if [[ ! "$max_jobs" =~ ^[0-9]+$ ]] || (( max_jobs < 1 )); then
        max_jobs=3
    fi

    local -a labels=()
    local -a commands=()
    local -a job_logs=()
    local -a statuses=()
    local -a pids=()

    local spec label command index=0

    for spec in "$@"; do
        label="${spec%%|*}"
        command="${spec#*|}"

        labels+=("$label")
        commands+=("$command")
        job_logs+=("$LOG_DIR/${UI_NAME}-job-$$-${index}.log")

        index=$(( index + 1 ))
    done

    local total="${#labels[@]}"

    if (( total == 0 )); then
        return 0
    fi

    log "=== $title (parallel, max ${max_jobs}) ==="

    _spin_start "$title"

    local start=0
    while (( start < total )); do
        pids=()

        for (( i = start; i < start + max_jobs && i < total; i++ )); do
            (
                # shellcheck disable=SC2086
                eval "${commands[$i]}"
            ) >> "${job_logs[$i]}" 2>&1 &
            pids[$i]=$!
        done

        for (( i = start; i < start + max_jobs && i < total; i++ )); do
            if wait "${pids[$i]}"; then
                statuses[$i]=0
            else
                statuses[$i]=1
            fi
        done

        start=$(( start + max_jobs ))
    done

    local overall=0
    for (( i = 0; i < total; i++ )); do
        if (( statuses[$i] != 0 )); then
            overall=1
            break
        fi
    done

    if (( overall == 0 )); then
        _spin_stop ok
    else
        _spin_stop fail
    fi

    for (( i = 0; i < total; i++ )); do
        if (( statuses[$i] == 0 )); then
            printf '   ✅ %s\n' "${labels[$i]}"
        else
            printf '   ❌ %s  📄 %s%s%s\n' \
                "${labels[$i]}" "$DIM" "${job_logs[$i]}" "$NC"
        fi
    done

    return "$overall"
}

# -----------------------------------------------------------------------------
# Sudo
# -----------------------------------------------------------------------------

ensure_sudo() {
    if [[ "$EUID" -eq 0 ]]; then
        return 0
    fi

    info "🔐 Requesting administrator privileges..."
    sudo -v >> "$LOG_FILE" 2>&1

    (
        while true; do
            sudo -n true 2>/dev/null || exit
            sleep 60
            kill -0 "$$" 2>/dev/null || exit
        done
    ) 2>/dev/null &
}