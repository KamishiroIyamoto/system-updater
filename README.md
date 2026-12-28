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
- ✅ Optional `apt-fast` support
- ✅ Safe ordering: APT runs before APT-based plugins
- ✅ Supports many package managers: APT, Flatpak, Snap, DNF, Zypper, Homebrew, Nix, Zero Install, Spack, eget
- ✅ Optional autostart: run `u` on every boot via a systemd service

---

## Extensions

Application-specific updaters live in **[a separate repository](https://github.com/KamishiroIyamoto/system-updater-extensions)**.

Once installed there, `u` picks them up automatically. No changes to `u` are needed.

---

## Requirements

- Ubuntu or a Debian-based distribution
- `bash`, `curl`, `sudo`
- `flatpak`, `snap`, `dnf`, `zypper`, `brew`, `nix-env`, `0install`, `spack`, `eget`, `fwupdmgr` - optional; each is skipped automatically when not installed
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

1. **APT** (serial; owns the dpkg and APT locks)
   - `apt update` - retries up to 5 times on lock contention
   - checks for upgrades; if any exist, runs `apt full-upgrade -y`

2. **Parallel package managers** (max 2 at a time)
   - Flatpak
   - Snap
   - DNF (if installed)
   - Zypper (if installed)
   - Homebrew (if installed)
   - Nix (if installed)
   - Zero Install (if installed)
   - Spack (if installed)
   - eget (if installed)

3. **Plugins** (parallel, bounded by `UPDATE_JOBS`)
   - Every executable file matching `~/.local/bin/update-*` is discovered automatically.
   - Plugins run in parallel, bounded by `UPDATE_JOBS`.

4. **Cleanup** (parallel, max 2 at a time)
   - APT: autoremove and purge
   - Flatpak: unused runtimes
   - Snap: disabled revisions
   - DNF: autoremove and clean
   - Zypper: clean and purge old kernels
   - Homebrew: cleanup
   - Nix: collect garbage
   - Zero Install: optimize store
   - Spack: clean

5. **APT cache cleanup**
   - `apt autoclean -y`

6. **Firmware** (optional)
   - `fwupdmgr refresh --force`
   - `fwupdmgr update -y` - exit code `2` ("no updatable devices") is treated as success

---

## Configuration

| Variable | Default | Purpose |
|---|---|---|
| `UPDATE_JOBS` | `3` | Number of plugin jobs run in parallel |
| `UPDATE_SKIP_PLUGINS` | empty | Space-separated plugin names or package prefixes to skip. `"rscode"` skips every `rscode-*` plugin. |
| `UPDATE_USE_APT_FAST` | `0` | Use `apt-fast` when installed |
| `UPDATE_APT_PIPELINE` | `0` | Enable APT HTTP pipelining options |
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

### Package managers

Flatpak, Snap, DNF, Zypper, Homebrew, Nix, Zero Install, Spack and eget are
independent of each other. `u` runs them in parallel with a small job limit,
so updates from one manager never wait for another.

### Plugins

Plugins run in parallel with a bounded job count:

```bash
UPDATE_JOBS=4 u
```

---

## Logs

`u` hides package-manager noise, shows a spinner and clear status lines, and writes full logs to:

```text
~/.local/state/system-update/<script>-<timestamp>.log
```

Parallel jobs create per-job logs:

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