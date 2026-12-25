# system-updater

[![Clones](https://img.shields.io/badge/dynamic/json?url=https://raw.githubusercontent.com/KamishiroIyamoto/system-updater/badges/clones.json&query=$.total_short&label=Clones&logo=github&logoColor=white)](https://github.com/KamishiroIyamoto/system-updater)
[![Views](https://img.shields.io/badge/dynamic/json?url=https://raw.githubusercontent.com/KamishiroIyamoto/system-updater/badges/views.json&query=$.total_short&label=Views&logo=github&logoColor=white)](https://github.com/KamishiroIyamoto/system-updater)
[![ShellCheck](https://img.shields.io/github/actions/workflow/status/KamishiroIyamoto/system-updater/shellcheck.yml?label=ShellCheck&logo=github&logoColor=white)](https://github.com/KamishiroIyamoto/system-updater/actions/workflows/shellcheck.yml)
[![License](https://img.shields.io/github/license/KamishiroIyamoto/system-updater?logo=github&logoColor=white&color=blue&label=License)](https://github.com/KamishiroIyamoto/system-updater/blob/main/LICENSE)

A small, beautiful, and extensible system updater for Ubuntu and Debian‑based distributions.

---

## Features

- ✅ One command for the whole system
- ✅ No log noise in the terminal unless a step fails
- ✅ Automatic plugin discovery
- ✅ Optional parallel plugin execution
- ✅ Optional parallel Flatpak updates
- ✅ Optional `apt-fast` support
- ✅ Safe ordering: APT runs before APT-based plugins
- ✅ Optional autostart: run `u` on every boot via a systemd service

---

## Extensions

Application-specific updaters live in **[a separate repository](https://github.com/KamishiroIyamoto/system-updater-extensions)**.

Once installed there, `u` picks them up automatically. No changes to `u` are needed.

---

## Requirements

- Ubuntu or a Debian-based distribution
- `bash`, `curl`, `sudo`
- `flatpak` - optional
- `snap` - optional
- `fwupdmgr` - optional
- `apt-fast` - optional
- `systemd` - optional, for autostart

---

## Installation

### One-click install

```bash
curl -fsSL \
  https://raw.githubusercontent.com/KamishiroIyamoto/system-updater/main/install.sh \
  -o /tmp/install.sh
bash /tmp/install.sh
```

By default the installer also creates and enables a systemd service
that runs `u` on every boot. See [Autostart](#autostart) below.

To install without autostart:

```bash
bash /tmp/install.sh --no-autostart
```

Then install any extensions you want from **[the extensions repository](https://github.com/KamishiroIyamoto/system-updater-extensions)**.

### Manual install

```bash
git clone https://github.com/KamishiroIyamoto/system-updater.git
cd system-updater
bash install.sh
```

---

## Usage

### Update everything

```bash
u
```

### Help

```bash
u --help
```

---

## What `u` does

`u` runs these phases in order:

1. **APT**
   - `apt update`
   - `apt full-upgrade -y`
   - `apt autoremove --purge -y`

2. **Flatpak and Snap**
   - Flatpak and Snap updates run in parallel because they do not share package-manager locks.

3. **Flatpak cleanup**
   - `flatpak uninstall --unused -y`

4. **Plugins**
   - Every executable file matching `~/.local/bin/update-*` is discovered automatically.
   - Plugins run in parallel, bounded by `UPDATE_JOBS`.

5. **APT cache cleanup**
   - `apt autoclean -y`

6. **Firmware**
   - `fwupdmgr refresh --force`
   - `fwupdmgr update -y`

---

## Configuration

| Variable | Default | Purpose |
|---|---|---|
| `UPDATE_JOBS` | `3` | Number of plugin jobs run in parallel |
| `UPDATE_SKIP_PLUGINS` | empty | Space-separated plugin names to skip |
| `UPDATE_USE_APT_FAST` | `0` | Use `apt-fast` when installed |
| `UPDATE_APT_PIPELINE` | `0` | Enable APT HTTP pipelining options |
| `UPDATE_FLATPAK_PARALLEL` | `0` | Update Flatpak refs in parallel |
| `UPDATE_FLATPAK_JOBS` | `3` | Number of parallel Flatpak jobs |
| `UPDATE_LOG_DIR` | `~/.local/state/system-update` | Log directory |

---

## Autostart

The installer creates a systemd service that runs `u` on every boot.
See [docs/AUTOSTART.md](docs/AUTOSTART.md) for details.

Disable it with:

```bash
bash /tmp/install.sh --no-autostart
```

or:

```bash
sudo systemctl disable system-updater.service
```

---

## Performance notes

### APT

`apt` downloads packages mostly sequentially. Options:

- **apt-fast** - parallel downloads via multiple connections.
- **APT HTTP pipelining** - `Acquire::http::Pipeline-Depth=5`.
- **Local mirror** - usually the biggest win. Edit `/etc/apt/sources.list` or `/etc/apt/sources.list.d/`.

### Flatpak

`flatpak update` downloads refs sequentially by default. Enable parallel mode with:

```bash
UPDATE_FLATPAK_PARALLEL=1 UPDATE_FLATPAK_JOBS=4 u
```

### Snap

`snap refresh` already uses snapd’s internal refresh logic.

### Plugins

Plugins run in parallel with a bounded job count:

```bash
UPDATE_JOBS=4 u
```

Avoid writing plugins that all touch the same package-manager lock at the same time.

---

## Logs

`u` hides package-manager noise, shows a spinner and clear status lines, and writes full logs to:

```text
~/.local/state/system-update/<script>-<timestamp>.log
```

Parallel plugin jobs create per-job logs:

```text
~/.local/state/system-update/u-job-<pid>-<index>.log
```

Logs are kept only when at least one step failed. If everything succeeded,
the log files are removed automatically.

Clean old logs:

```bash
find ~/.local/state/system-update -type f -mtime +30 -delete
```

---

## Extending the updater

See `docs/EXTENDING.md`.

Short version:

1. Create `~/.local/bin/update-myapp`.
2. Make it executable.
3. Source `~/.local/lib/update-ui.sh`.
4. Use `header`, `step_fn`, and `footer`.

`u` discovers it automatically.

---

## Uninstall

Remove the core files:

```bash
rm -f ~/.local/bin/u
rm -f ~/.local/lib/update-ui.sh
rm -rf ~/.local/state/system-update
```

Remove the autostart service:

```bash
sudo systemctl disable system-updater.service
sudo rm /etc/systemd/system/system-updater.service
sudo systemctl daemon-reload
```

Extensions from the extensions repository should be removed manually:

```bash
rm -f ~/.local/bin/update-*
```

---

## Contributing

See [CONTRIBUTING.md](docs/CONTRIBUTING.md).

---

## License

MIT