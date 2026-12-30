# Autostart

`install.sh` can create a systemd service that runs `u` once at boot.
This is enabled by default. It can be turned off with `--no-autostart`.

---

## What gets installed

The installer writes:

```text
/etc/systemd/system/system-updater.service
```

and enables it with:

```bash
systemctl enable system-updater.service
```

---

## The unit file

```ini
[Unit]
Description=Run system-updater at boot
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/home/<user>/.local/bin/u
Environment=HOME=/home/<user>
TimeoutStartSec=1800

[Install]
WantedBy=multi-user.target
```

### Why it looks like this

| Setting | Reason |
|---|---|
| runs as `root` | system package managers (`apt`, `dnf`, `zypper`, `flatpak`, `snap`, etc.) require root |
| `Environment=HOME=/home/<user>` | plugins look up `~/.opencode`, `~/.local`, `~/.config`; without this they would search under `/root` |
| `Type=oneshot` | the update runs once and exits |
| `After=network-online.target` | the update needs working network access |
| `TimeoutStartSec=1800` | package manager updates + plugins can take a while |
| `WantedBy=multi-user.target` | the service starts in the normal multi-user boot |

The service does **not** use a user systemd instance, because a user
instance cannot run system package managers without additional `sudoers`
configuration.

---

## Checking the service

```bash
# Is it enabled?
systemctl is-enabled system-updater.service

# Current status
systemctl status system-updater.service

# Logs of the last boot-time run
journalctl -u system-updater.service -b

# Logs of every recorded boot
journalctl -u system-updater.service --list-boots
```

---

## Running it manually

```bash
sudo systemctl start system-updater.service
```

---

## Disabling autostart

Temporarily (until you enable it again):

```bash
sudo systemctl disable system-updater.service
```

Permanently (remove the service file too):

```bash
sudo systemctl disable system-updater.service
sudo rm /etc/systemd/system/system-updater.service
sudo systemctl daemon-reload
```

---

## Changing the update options

The systemd service does not read your shell environment. Options such as
`UPDATE_JOBS` or `UPDATE_SKIP_PLUGINS` must be added to the unit file.

Use:

```bash
sudo systemctl edit system-updater.service
```

and add an override:

```ini
[Service]
Environment=UPDATE_JOBS=5
Environment=UPDATE_SKIP_PLUGINS=rscode
```

Then:

```bash
sudo systemctl daemon-reload
```

---

## Notes

- The service is only created after `u` has been copied to `~/.local/bin/`.
  If you move `u` somewhere else, update `ExecStart` accordingly.
- If you install `u` as a different user later, re-run `install.sh` as that
  user to refresh both `ExecStart` and `Environment=HOME`.
- The service runs as root. Plugins execute as root as well. If a plugin
  needs an unprivileged user, it must drop privileges itself.
- Logs kept by `u` live under `~/.local/state/system-update/` and are
  removed automatically when a run completes with no failures.
- The service is idempotent: running it twice in a row is safe.