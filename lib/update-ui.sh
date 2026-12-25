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
#
# Plugin reporting:
#   Call report_updates "short description" when your plugin actually
#   updates something. The main updater reads it and shows the description
#   next to the plugin label. Do not call it when there is nothing to update.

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
# Failure tracking
# -----------------------------------------------------------------------------

UI_HAD_FAILURE=0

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
# Plugin reporting
# -----------------------------------------------------------------------------

report_updates() {
    local message="$1"
    if [[ -n "${UI_UPDATE_REPORT:-}" ]]; then
        printf '%s\n' "$message" >> "$UI_UPDATE_REPORT"
    fi
}

_read_report() {
    local file="$1"
    if [[ -s "$file" ]]; then
        awk 'BEGIN{s=""} {s=s (s?"; ":"") $0} END{print s}' "$file"
    fi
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

_spin_start_search() {
    SMSG="$1"

    if [[ ! -t 1 ]]; then
        return 0
    fi

    (
        i=0
        while true; do
            printf '\r%s %s 🔎' "${SPIN[$i]}" "$SMSG"
            i=$(( (i + 1) % 10 ))
            sleep 0.08
        done
    ) &
    SPID=$!
}

_spin_kill() {
    if [[ -n "$SPID" ]]; then
        kill "$SPID" 2>/dev/null || true
        wait "$SPID" 2>/dev/null || true
        SPID=""
    fi

    if [[ -t 1 ]]; then
        printf '\r\033[K'
    fi
}

_spin_clear() {
    _spin_kill
}

_spin_stop() {
    local state="${1:-ok}"

    _spin_kill

    case "$state" in
        ok)
            printf '✅ %s\n' "$SMSG"
            ;;
        fail)
            UI_HAD_FAILURE=1
            printf '❌ %s\n' "$SMSG"
            ;;
        warn)
            printf '⚠️  %s\n' "$SMSG"
            ;;
    esac
}

_spin_stop_search() {
    local message="$1"
    local state="$2"
    local info="${3:-}"

    _spin_kill

    case "$state" in
        ok)
            printf '✅ %s: no updates\n' "$message"
            ;;
        found)
            printf '✔️ %s — %s\n' "$message" "$info"
            ;;
        fail)
            UI_HAD_FAILURE=1
            printf '❌ %s\n' "$message"
            ;;
    esac
}

_spin_stop_apply() {
    local message="$1"

    _spin_kill
    printf '✅ %s: installed\n' "$message"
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

    if (( UI_HAD_FAILURE == 0 )); then
        rm -f "$LOG_FILE" || true
        rm -f "$LOG_DIR/${UI_NAME}-job-$$-"*.log || true
        rm -f "$LOG_DIR/${UI_NAME}-job-report-$$-"*.txt || true
    else
        printf '\n📄 Log: %s%s%s\n' "$DIM" "$LOG_FILE" "$NC"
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
        return 1
    fi
}

step_fn() {
    local message="$1"
    local function_name="$2"
    shift 2

    log "=== $message ==="

    UI_UPDATE_REPORT="$(mktemp)"
    export UI_UPDATE_REPORT

    _spin_start "$message"

    if "$function_name" "$@" >> "$LOG_FILE" 2>&1; then
        local report=""
        report="$(_read_report "$UI_UPDATE_REPORT")"
        rm -f "$UI_UPDATE_REPORT"
        unset UI_UPDATE_REPORT

        if [[ -n "$report" ]]; then
            _spin_kill
            printf '✅ %s — %s\n' "$message" "$report"
        else
            _spin_stop ok
        fi
        return 0
    else
        rm -f "$UI_UPDATE_REPORT"
        unset UI_UPDATE_REPORT
        _spin_stop fail
        return 1
    fi
}

# -----------------------------------------------------------------------------
# Update step: check, then apply only when updates exist
# -----------------------------------------------------------------------------

step_update() {
    local message="$1"
    local check_fn="$2"
    local apply_fn="$3"

    log "=== $message ==="

    _spin_start_search "$message"

    local check_result=""
    check_result="$("$check_fn" 2>/dev/null || true)"
    log "check: $check_result"

    if [[ -z "$check_result" ]]; then
        _spin_stop_search "$message" ok
        return 0
    fi

    _spin_stop_search "$message" found "$check_result"

    log "=== $message (apply) ==="
    _spin_start "$message"

    if "$apply_fn" >> "$LOG_FILE" 2>&1; then
        _spin_stop_apply "$message"
        return 0
    else
        _spin_stop fail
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
    local -a job_reports=()
    local -a statuses=()
    local -a pids=()

    local spec label command index=0

    for spec in "$@"; do
        label="${spec%%|*}"
        command="${spec#*|}"

        labels+=("$label")
        commands+=("$command")
        job_logs+=("$LOG_DIR/${UI_NAME}-job-$$-${index}.log")
        job_reports+=("$LOG_DIR/${UI_NAME}-job-report-$$-${index}.txt")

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
            : > "${job_reports[$i]}"

            (
                export UI_UPDATE_REPORT="${job_reports[$i]}"
                eval "${commands[$i]}"
            ) >> "${job_logs[$i]}" 2>&1 &
            pids[i]=$!
        done

        for (( i = start; i < start + max_jobs && i < total; i++ )); do
            if wait "${pids[i]}"; then
                statuses[i]=0
            else
                statuses[i]=1
            fi
        done

        start=$(( start + max_jobs ))
    done

    local overall=0
    for (( i = 0; i < total; i++ )); do
        if (( statuses[i] != 0 )); then
            overall=1
            break
        fi
    done

    if (( overall != 0 )); then
        UI_HAD_FAILURE=1
    fi

    _spin_clear
    printf '%s\n' "$title"

    for (( i = 0; i < total; i++ )); do
        if (( statuses[i] == 0 )); then
            local report=""
            report="$(_read_report "${job_reports[$i]}")"

            if [[ -n "$report" ]]; then
                printf '   ✅ %s — %s\n' "${labels[$i]}" "$report"
            else
                printf '   ✅ %s\n' "${labels[$i]}"
            fi
        else
            printf '   ❌ %s  📄 %s%s%s\n' \
                "${labels[$i]}" "$DIM" "${job_logs[$i]}" "$NC"
        fi

        rm -f "${job_reports[$i]}"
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
    sudo -v

    (
        while true; do
            sudo -n true 2>/dev/null || exit
            sleep 60
            kill -0 "$$" 2>/dev/null || exit
        done
    ) 2>/dev/null &
}

# -----------------------------------------------------------------------------
# Architecture detection
# -----------------------------------------------------------------------------

detect_arch() {
    if command -v dpkg >/dev/null 2>&1; then
        dpkg --print-architecture
        return
    fi

    case "$(uname -m)" in
        x86_64)  echo "amd64" ;;
        aarch64) echo "arm64" ;;
        armv7l)  echo "armhf" ;;
        i686)    echo "i386" ;;
        riscv64) echo "riscv64" ;;
        *)       uname -m ;;
    esac
}

detect_arch_aliases() {
    case "$(detect_arch)" in
        amd64) echo "amd64 x86_64 x64" ;;
        arm64) echo "arm64 aarch64 armv8" ;;
        armhf) echo "armhf armv7 armv7l" ;;
        i386)  echo "i386 i686 x86" ;;
        *)     detect_arch ;;
    esac
}