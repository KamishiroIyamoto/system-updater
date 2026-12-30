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
            printf '✔️ %s - %s\n' "$message" "$info"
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

SUDO_KEEPALIVE_PID=""

_cleanup() {
    if declare -F _script_cleanup >/dev/null 2>&1; then
        _script_cleanup || true
    fi

    if [[ -n "${SPID:-}" ]]; then
        kill "$SPID" 2>/dev/null || true
        wait "$SPID" 2>/dev/null || true
    fi

    if [[ -n "${SUDO_KEEPALIVE_PID:-}" ]]; then
        kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
        wait "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
        SUDO_KEEPALIVE_PID=""
    fi

    if (( UI_HAD_FAILURE == 0 )); then
        rm -f "$LOG_FILE" || true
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

    local external_report="${UI_UPDATE_REPORT:-}"
    local own_report=""

    if [[ -z "$external_report" ]]; then
        own_report="$(mktemp)"
        UI_UPDATE_REPORT="$own_report"
    fi
    export UI_UPDATE_REPORT

    log "=== $message ==="

    _spin_start "$message"

    if "$function_name" "$@" >> "$LOG_FILE" 2>&1; then
        local report=""
        if [[ -n "$own_report" ]]; then
            report="$(_read_report "$own_report")"
            rm -f "$own_report"
            unset UI_UPDATE_REPORT
        fi

        if [[ -n "$report" ]]; then
            _spin_kill
            printf '✅ %s - %s\n' "$message" "$report"
        else
            _spin_stop ok
        fi
        return 0
    else
        if [[ -n "$own_report" ]]; then
            rm -f "$own_report"
            unset UI_UPDATE_REPORT
        fi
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
    local spec label command index=0

    for spec in "$@"; do
        label="${spec%%|*}"
        command="${spec#*|}"
        labels+=("$label")
        commands+=("$command")
        index=$(( index + 1 ))
    done

    local total="${#labels[@]}"
    if (( total == 0 )); then
        return 0
    fi

    log "=== $title (parallel, max ${max_jobs}) ==="

    local state_dir
    state_dir="$(mktemp -d)"

    local -a job_state=()
    local -a pids=()
    local -a report_files=()
    local -a log_files=()
    local -a state_files=()
    local -a report_cache=()

    for (( i=0; i<total; i++ )); do
        job_state[i]="pending"
        pids[i]=""
        report_files[i]="$LOG_DIR/${UI_NAME}-job-report-$$-${i}.txt"
        log_files[i]="$LOG_DIR/${UI_NAME}-job-$$-${i}.log"
        state_files[i]="$state_dir/state-${i}"
        : > "${report_files[i]}"
        : > "${log_files[i]}"
        : > "${state_files[i]}"
        report_cache[i]=""
    done

    local next_job=0
    local active_count=0

    _launch_job() {
        local i="$1"
        job_state[i]="running"
        (
            export UI_UPDATE_REPORT="${report_files[i]}"
            if "${commands[i]}" > "${log_files[i]}" 2>&1; then
                printf 'done\n' > "${state_files[i]}"
            else
                printf 'failed\n' > "${state_files[i]}"
            fi
        ) &
        pids[i]=$!
        active_count=$(( active_count + 1 ))
    }

    local use_live_ui=0
    if [[ -t 1 ]] && command -v tput >/dev/null 2>&1 && tput cuu 1 >/dev/null 2>&1; then
        use_live_ui=1
    fi

    if (( use_live_ui == 1 )); then
        printf '%s\n' "$title"
        for (( i=0; i<total; i++ )); do
            printf '\n'
        done
    fi

    while (( next_job < total && active_count < max_jobs )); do
        _launch_job "$next_job"
        next_job=$(( next_job + 1 ))
    done

    local frame=0
    while (( active_count > 0 )); do
        for (( i=0; i<total; i++ )); do
            [[ "${job_state[i]}" != "running" ]] && continue

            local pid="${pids[i]:-}"
            [[ -z "$pid" ]] && continue

            local s=""
            IFS= read -r s < "${state_files[i]}" 2>/dev/null || s=""

            if [[ -z "$s" ]]; then
                if [[ -f "/proc/$pid/stat" ]]; then
                    local stat_content=""
                    IFS= read -r stat_content < "/proc/$pid/stat" 2>/dev/null || true

                    if [[ -n "$stat_content" ]]; then
                        local rest="${stat_content##*) }"
                        local proc_state="${rest%% *}"
                        if [[ "$proc_state" == "Z" ]]; then
                            s="failed"
                        fi
                    fi
                elif ! kill -0 "$pid" 2>/dev/null; then
                    s="failed"
                fi
            fi

            if [[ -n "$s" ]]; then
                wait "$pid" 2>/dev/null || true
                pids[i]=""
                active_count=$(( active_count - 1 ))
                job_state[i]="$s"

                if [[ "$s" == "done" ]]; then
                    report_cache[i]="$(_read_report "${report_files[i]}")"
                fi

                if (( next_job < total )); then
                    _launch_job "$next_job"
                    next_job=$(( next_job + 1 ))
                fi
            fi
        done

        if (( use_live_ui == 1 )); then
            tput cuu "$total"
            for (( i=0; i<total; i++ )); do
                local line
                case "${job_state[i]}" in
                    pending)
                        line="   ${DIM}⏸️  ${labels[i]}${NC}"
                        ;;
                    running)
                        line="   ${SPIN[$frame]} ${labels[i]}"
                        ;;
                    done)
                        local report="${report_cache[i]:-}"
                        if [[ -n "$report" ]]; then
                            line="   ✅ ${labels[i]} - ${report}"
                        else
                            line="   ✅ ${labels[i]}"
                        fi
                        ;;
                    failed)
                        line="   ❌ ${labels[i]}  📄 ${DIM}${log_files[i]}${NC}"
                        ;;
                esac
                tput el
                printf '%s\n' "$line"
            done
            frame=$(( (frame + 1) % 10 ))
        fi

        sleep 0.08
    done

    local overall=0
    for (( i=0; i<total; i++ )); do
        if [[ "${job_state[i]}" == "failed" ]]; then
            overall=1
            UI_HAD_FAILURE=1
            break
        fi
    done

    if (( use_live_ui == 0 )); then
        printf '%s\n' "$title"
        for (( i=0; i<total; i++ )); do
            if [[ "${job_state[i]}" == "failed" ]]; then
                printf '   ❌ %s  📄 %s%s%s\n' "${labels[i]}" "$DIM" "${log_files[i]}" "$NC"
            else
                local report="${report_cache[i]:-}"
                if [[ -n "$report" ]]; then
                    printf '   ✅ %s - %s\n' "${labels[i]}" "$report"
                else
                    printf '   ✅ %s\n' "${labels[i]}"
                fi
            fi
        done
    fi

    for (( i=0; i<total; i++ )); do
        rm -f "${report_files[i]}" || true
        if [[ "${job_state[i]}" == "done" ]]; then
            rm -f "${log_files[i]}" || true
        fi
    done

    rm -rf "$state_dir"
    return "$overall"
}

# -----------------------------------------------------------------------------
# Sudo
# -----------------------------------------------------------------------------

SUDO=()
if [[ "$EUID" -ne 0 ]]; then
    SUDO=(sudo)
fi

as_root() {
    if (( ${#SUDO[@]} > 0 )); then
        "${SUDO[@]}" "$@"
    else
        "$@"
    fi
}

github_api_get() {
    local url="$1"
    local curl_args=(-fsSL)

    if [[ -n "${GITHUB_TOKEN:-}" ]]; then
        curl_args+=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
    fi

    curl "${curl_args[@]}" "$url"
}

github_release_tag() {
    local json="${1:-}"
    local tag=""

    tag="$(
        printf '%s\n' "$json" |
            grep -oE '"tag_name"[[:space:]]*:[[:space:]]*"[^"]+"' |
            head -n 1 |
            sed -E 's/^.*"([^"]+)"$/\1/' ||
            true
    )"

    printf '%s\n' "${tag#v}"
}

github_release_asset_urls() {
    local json="${1:-}"

    printf '%s\n' "$json" |
        grep -oE '"browser_download_url"[[:space:]]*:[[:space:]]*"[^"]+"' |
        sed -E 's/^.*"([^"]+)"$/\1/' ||
        true
}

github_release_asset_url() {
    local json="${1:-}"
    local filename="$2"
    local url=""

    while IFS= read -r url; do
        if [[ "${url##*/}" == "$filename" ]]; then
            printf '%s\n' "$url"
            return 0
        fi
    done < <(github_release_asset_urls "$json")

    return 1
}

version_ge() {
    local current="${1#v}"
    local latest="${2#v}"
    local highest

    [[ "$current" == "$latest" ]] && return 0

    highest="$(
        printf '%s\n%s\n' "$current" "$latest" |
            sort -V |
            tail -n 1
    )"
    [[ "$highest" == "$current" ]]
}

deb_version_ge() {
    local current="$1"
    local latest="$2"

    if command -v dpkg >/dev/null 2>&1; then
        dpkg --compare-versions "$current" ge "$latest"
    else
        version_ge "$current" "$latest"
    fi
}

deb_package_version() {
    local package="$1"
    local info status version

    info="$(dpkg-query -W -f='${Status}|${Version}' "$package" 2>/dev/null)" || return 1
    status="${info%%|*}"
    version="${info#*|}"

    if [[ "$status" != "install ok installed" || -z "$version" || "$version" == "$info" ]]; then
        return 1
    fi

    printf '%s\n' "$version"
}

install_deb_package() {
    local deb_file="$1"

    if ! command -v apt >/dev/null 2>&1; then
        echo "❌ apt is required to install .deb packages." >&2
        return 1
    fi

    ensure_sudo || return 1
    as_root env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a \
        apt -o DPkg::Lock::Timeout=60 install -y "$deb_file"
}

install_binary_atomic() {
    local src="$1"
    local destination="$2"
    local directory tmp_file

    directory="$(dirname "$destination")"
    tmp_file="${destination}.tmp.$$"

    if [[ -w "$directory" ]]; then
        if ! install -m 0755 "$src" "$tmp_file"; then
            rm -f "$tmp_file" || true
            return 1
        fi
        mv -f "$tmp_file" "$destination" || {
            rm -f "$tmp_file" || true
            return 1
        }
        return 0
    fi

    ensure_sudo || return 1
    if ! as_root install -m 0755 "$src" "$tmp_file"; then
        as_root rm -f "$tmp_file" || true
        return 1
    fi
    if ! as_root mv -f "$tmp_file" "$destination"; then
        as_root rm -f "$tmp_file" || true
        return 1
    fi
}

ensure_sudo() {
    if [[ "$EUID" -eq 0 ]]; then
        return 0
    fi

    info "🔐 Requesting administrator privileges..."
    sudo -v || return 1

    (
        while true; do
            sudo -n true 2>/dev/null || exit
            sleep 60
            kill -0 "$$" 2>/dev/null || exit
        done
    ) 2>/dev/null &
    SUDO_KEEPALIVE_PID=$!
    return 0
}

# -----------------------------------------------------------------------------
# Architecture detection
# -----------------------------------------------------------------------------

detect_arch() {
    case "$(uname -m)" in
        x86_64|amd64)   echo "amd64" ;;
        aarch64|arm64)  echo "arm64" ;;
        armv7l|armv7)   echo "armhf" ;;
        i386|i686)      echo "i386" ;;
        riscv64)        echo "riscv64" ;;
        ppc64le)        echo "ppc64le" ;;
        s390x)          echo "s390x" ;;
        *)              uname -m ;;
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