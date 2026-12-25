#!/bin/bash
set -euo pipefail

# -----------------------------------------------------------------------------
# Configuration
# -----------------------------------------------------------------------------

INSTALL_BIN="${HOME}/.local/bin"
INSTALL_LIB="${HOME}/.local/lib"

SERVICE_NAME="system-updater"
SERVICE_FILE="/etc/systemd/system/${SERVICE_NAME}.service"

# -----------------------------------------------------------------------------
# Argument parsing
# -----------------------------------------------------------------------------

AUTOSTART=1

for arg in "$@"; do
    case "$arg" in
        --no-autostart)
            AUTOSTART=0
            ;;
        --help|-h)
            cat <<'EOF'
Usage: install.sh [--no-autostart]

Install system-updater.

Options:
  --no-autostart   Do not create the systemd service for boot-time updates
  --help, -h       Show this help
EOF
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 1
            ;;
    esac
done

# -----------------------------------------------------------------------------
# Local repository detection
# -----------------------------------------------------------------------------

LOCAL_SOURCE=""
_SELF="${BASH_SOURCE[0]:-}"

if [[ -n "$_SELF" && -f "$_SELF" ]]; then
    SCRIPT_DIR="$(cd "$(dirname "$_SELF")" && pwd)"
    if [[ -f "${SCRIPT_DIR}/lib/update-ui.sh" ]]; then
        LOCAL_SOURCE="$SCRIPT_DIR"
    fi
fi

# -----------------------------------------------------------------------------
# Install files
# -----------------------------------------------------------------------------

mkdir -p "$INSTALL_BIN" "$INSTALL_LIB"

install_file() {
    local relative_path="$1"
    local destination="$2"

    if [[ -n "$LOCAL_SOURCE" && -f "${LOCAL_SOURCE}/${relative_path}" ]]; then
        install -m 0755 "${LOCAL_SOURCE}/${relative_path}" "$destination"
    else
        curl -fsSL "https://raw.githubusercontent.com/KamishiroIyamoto/system-updater/main/${relative_path}" -o "$destination"
        chmod +x "$destination"
    fi
}

echo "📦 Installing system-updater..."
echo ""

install_file "lib/update-ui.sh" "${INSTALL_LIB}/update-ui.sh"
install_file "bin/u" "${INSTALL_BIN}/u"

# -----------------------------------------------------------------------------
# PATH
# -----------------------------------------------------------------------------

add_to_path() {
    local bin_dir="$HOME/.local/bin"
    local shell_rc="$HOME/.bashrc"

    case "${SHELL:-}" in
        *zsh)  shell_rc="$HOME/.zshrc" ;;
        *bash) shell_rc="$HOME/.bashrc" ;;
        *)     shell_rc="$HOME/.profile" ;;
    esac

    if [[ ":$PATH:" == *":${bin_dir}:"* ]]; then
        return 0
    fi

    if [[ -f "$shell_rc" ]] && grep -qF "$bin_dir" "$shell_rc"; then
        return 0
    fi

    # shellcheck disable=SC2016
    printf '\nexport PATH="$HOME/.local/bin:$PATH"\n' >> "$shell_rc"
    echo "✅ Added ~/.local/bin to PATH in ${shell_rc}"
}

add_to_path

# -----------------------------------------------------------------------------
# Autostart service
# -----------------------------------------------------------------------------

install_autostart() {
    echo ""
    echo "⚙️  Configuring autostart service..."

    # Ensure we can write to /etc/systemd/system
    if [[ ! -w /etc/systemd/system ]]; then
        echo "   This step needs root privileges to create a systemd service."
        echo "   You will be prompted for your password."
        sudo -v
    fi

    sudo tee "$SERVICE_FILE" > /dev/null <<EOF
[Unit]
Description=Run system-updater at boot
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=${INSTALL_BIN}/u
Environment=HOME=${HOME}
TimeoutStartSec=1800

[Install]
WantedBy=multi-user.target
EOF

    sudo chmod 644 "$SERVICE_FILE"

    sudo systemctl daemon-reload
    sudo systemctl enable "${SERVICE_NAME}.service"

    echo "✅ Autostart service installed and enabled."
    echo "   It will run on every boot."
    echo ""
    echo "   To disable it:"
    echo "     sudo systemctl disable ${SERVICE_NAME}.service"
}

if (( AUTOSTART == 1 )); then
    install_autostart
else
    echo ""
    echo "⏭️  Skipping autostart service (--no-autostart)."
fi

# -----------------------------------------------------------------------------
# Done
# -----------------------------------------------------------------------------

echo ""
echo "✅ system-updater is installed."
echo ""
echo "Run:"
echo "  u"
echo ""
echo "Optional extensions:"
echo "  https://github.com/KamishiroIyamoto/system-updater-extensions"
echo ""