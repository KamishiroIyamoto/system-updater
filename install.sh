#!/bin/bash
set -euo pipefail

REPO_RAW="https://raw.githubusercontent.com/KamishiroIyamoto/system-updater/main"

INSTALL_BIN="${HOME}/.local/bin"
INSTALL_LIB="${HOME}/.local/lib"

_SELF="${BASH_SOURCE[0]:-}"
SCRIPT_DIR=""

if [[ -n "$_SELF" && -f "$_SELF" ]]; then
    SCRIPT_DIR="$(cd "$(dirname "$_SELF")" && pwd)"
fi

LOCAL_SOURCE=""

if [[ -n "$SCRIPT_DIR" && -f "${SCRIPT_DIR}/lib/update-ui.sh" ]]; then
    LOCAL_SOURCE="$SCRIPT_DIR"
fi

mkdir -p "$INSTALL_BIN" "$INSTALL_LIB"

install_file() {
    local relative_path="$1"
    local destination="$2"

    if [[ -n "$LOCAL_SOURCE" && -f "${LOCAL_SOURCE}/${relative_path}" ]]; then
        install -m 0755 "${LOCAL_SOURCE}/${relative_path}" "$destination"
    else
        curl -fsSL "${REPO_RAW}/${relative_path}" -o "$destination"
        chmod +x "$destination"
    fi
}

echo "📦 Installing system-updater..."
echo ""

install_file "lib/update-ui.sh" "${INSTALL_LIB}/update-ui.sh"
install_file "bin/u" "${INSTALL_BIN}/u"

add_to_path() {
    local bin_dir="$HOME/.local/bin"
    local shell_rc="$HOME/.bashrc"

    case "${SHELL:-}" in
        *zsh)
            shell_rc="$HOME/.zshrc"
            ;;
        *bash)
            shell_rc="$HOME/.bashrc"
            ;;
        *)
            shell_rc="$HOME/.profile"
            ;;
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
    echo "   Restart your terminal or run: source ${shell_rc}"
}

add_to_path

echo ""
echo "✅ system-updater is installed."
echo ""
echo "Run:"
echo "  u"
echo ""
echo "Optional extensions:"
echo "  https://github.com/KamishiroIyamoto/system-updater-extensions"
echo ""