# Contributing

Thank you for considering a contribution.

---

## Ways to contribute

- Improve the shared UI library
- Improve performance
- Improve the main updater
- Improve documentation
- Fix bugs
- Improve ShellCheck coverage

Extensions live in **[a separate repository](https://github.com/KamishiroIyamoto/system-updater-extensions)**.

If you want to add a new extension, contribute there.

---

## Development setup

```bash
git clone https://github.com/KamishiroIyamoto/system-updater.git
cd system-updater
```

Install ShellCheck:

```bash
sudo apt update
sudo apt install shellcheck
```

Run the linter:

```bash
shellcheck \
  lib/update-ui.sh \
  install.sh \
  bin/u
```

---

## Code style

- Use `#!/bin/bash` or `#!/usr/bin/env bash`.
- Use `set -euo pipefail`.
- Quote variables.
- Prefer `[[ ... ]]` over `[ ... ]`.
- Use `local` inside functions.
- Keep output user-friendly.
- Write detailed logs to the log file, not to the terminal.

---

## UI rules

Use the shared library:

```bash
UI_NAME="u"
source "$HOME/.local/lib/update-ui.sh"
```

Use:

- `✅` for success
- `❌` for failure
- `⚠️` for warnings
- `📦`, `🗃️`, `📸`, `💬`, `💻`, `🎨`, `⚙️`, `🧹`, `🔐`, `📄`, `🎉` where appropriate

---

## Pull requests

Before opening a pull request:

- run ShellCheck
- test `u` on Ubuntu
- update `README.md` if behavior changes
- update `docs/EXTENDING.md` if the plugin contract changes

---

## Commit messages

```text
feat: add parallel flatpak updates
fix: handle missing snap
docs: document plugin discovery
```