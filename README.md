# 🦥⚓ LazyDock

> **"Why remember 40 Docker CLI flags when you have 10 fingers and 0 motivation?"**

[![Bash](https://img.shields.io/badge/Language-Bash_5.0+-4EAA25?logo=gnu-bash&logoColor=white)](https://www.gnu.org/software/bash/)
[![Docker](https://img.shields.io/badge/Docker-Compose_Ready-2496ED?logo=docker&logoColor=white)](https://www.docker.com/)
[![Laziness Level](https://img.shields.io/badge/Laziness-100%25-orange?logo=couchbase&logoColor=white)](#)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

---

## 🧐 What is LazyDock?

**LazyDock** is an interactive, zero-dependency, single-file Bash TUI for humans who are tired of typing:

```bash
docker compose --profile manual up -d my-insanely-long-container-name-prod
```
...only to realize you had a typo, your RAM is full of Linux page cache, and your Docker JSON log file has quietly grown to 45 Gigabytes.

**LazyDock** turns everyday container chores into single-digit keypresses. No Python runtime required. No Node.js build steps. No 200MB Go binary. Just pure, unadulterated, lightweight Bash.

---

## ✨ Features for the Truly Exhausted

| Icon | Feature | What It Actually Does |
| :---: | :--- | :--- |
| 🛑 | **Stop Containers** | See what’s running and kill one (or all of them) without copy-pasting container IDs like a peasant. |
| 🚀 | **One-Key Start** | Dynamically parses your `docker-compose.yaml` (including profiles) and launches services in detached mode. |
| 🔄 | **The "Turn It Off and On Again"** | Stops the container, flushes the host OS page cache, and boots it back up fresh. |
| 🔨 | **Rebuild & Recompile** | Choose between standard cached build or full `--no-cache` nuclear rebuild without remembering compose flags. |
| 🧹 | **Memory Unclogger** | Runs `sync && sudo sysctl -w vm.drop_caches=3` and prints your freed RAM so you can breathe again. |
| 📜 | **Lazy Log Viewer** | Tails the last 100 lines and follows live output with a single keypress. |
| 🧼 | **The Log Purge & Follow** | Truncates bloated Docker JSON log files to `0 bytes` in-place (`truncate -s 0`) and starts streaming fresh logs from clean slate. |
| 📊 | **Vitals Glance** | Instant container status table + host memory breakdown. |
| 🗺️ | **Compose File From Anywhere** | Pass any `docker-compose.yaml` path on the server — CLI argument or `LAZYDOCK_COMPOSE_FILE` env var. No need to copy the script next to your compose file. |
| 📂 | **Scan & Select** | Can't remember where you put that compose file? LazyDock scans your `$HOME` (depth ≤ 4) for `docker-compose.y(a)ml` / `compose.y(a)ml` and lets you pick one from a menu. Happens automatically at startup if no compose file is found near the script, or anytime via menu `[9]`. |

---

## 🖥️ Menu Preview

```text
======================================================
         🦥 LazyDock - Minimum Effort Docker          
======================================================
Project Directory: /your/project/dir
Compose File:      /your/project/dir/docker-compose.yaml

Actions:
  [1] 🛑 Stop running container(s)
  [2] 🚀 Start a container (docker compose up -d)
  [3] 🔄 Restart a container (Stop -> Drop Cache -> Start)
  [4] 🔨 Rebuild / Recompile & Start (--build)
  [5] 🧹 Drop Memory Caches (sync & sysctl drop_caches=3)
  [6] 📜 View Container Logs (-f --tail 100)
  [7] 🧼 Clear Container Log & Stream Fresh Logs
  [8] 📊 Show Status (Containers & Memory)
  [9] 📂 Scan for Compose Files (pick a different one)
  [q] 🚪 Exit

Enter your choice [1-9 or q]: 
```

If no compose file is resolved at startup (or via menu `[9]`), you'll land on the scanner screen instead:

```text
======================================================
         🦥 LazyDock - Minimum Effort Docker          
======================================================
Project Directory: /your/script/dir
Compose File:      

Scanning /your/home for docker compose files (max depth 4)...

  [1] 🐳 /your/home/github/myapp/docker-compose.yml
  [2] 🐳 /your/home/projects/stack/compose.yaml

  [b] Back to main menu

Enter choice: 
```

Picking a file drops you straight into the main menu — the chosen path appears under `Compose File:`.

---

## ⚡ Quickstart

### 1. Download into your project directory
Drop `lazydock.sh` right next to your `docker-compose.yaml` (or `docker-compose.yml`):

### 2. Run it
```bash
./lazydock.sh
```

Or point LazyDock at a compose file anywhere on the server:

```bash
./lazydock.sh /srv/apps/myapp/docker-compose.yaml
```

No compose file around? No problem — LazyDock scans your `$HOME` and lets you pick one from a menu (see below).

*(Tip: Add `alias ldock="./lazydock.sh"` to your `~/.bashrc` or `~/.zshrc` to achieve maximum sloth status).*

---

## ⚙️ Configuration (Optional)

### Compose File

LazyDock automatically detects `docker-compose.yaml` or `docker-compose.yml` next to the script. To use a compose file from anywhere on the server, supply it in either way (CLI argument wins):

```bash
# As an argument (relative paths resolve against the directory you launch from)
./lazydock.sh /opt/stacks/myapp/docker-compose.yml

# Or via environment variable
export LAZYDOCK_COMPOSE_FILE="/opt/stacks/myapp/docker-compose.yml"
./lazydock.sh
```

If the supplied file doesn't exist, LazyDock exits immediately with a usage hint instead of silently misbehaving. All actions (start, restart, rebuild, logs, service listing) operate on the selected file.

If no compose file is found (no argument, no env var, none next to the script), LazyDock scans `$HOME` for `docker-compose.yaml`, `docker-compose.yml`, `compose.yaml`, and `compose.yml` (max depth 4, skipping heavy dirs like `node_modules` and `.git`) and shows you a numbered list to pick from. You can also trigger this scan anytime with menu option `[9]` to switch to a different compose file mid-session.

### Profiles

If your services use Docker Compose **Profiles**, LazyDock defaults to `manual`. You can override this anytime:

```bash
export COMPOSE_PROFILES="prod,gpu"
./lazydock.sh
```

---

## 💡 Why `truncate -s 0` for logs?

Docker’s default `json-file` logging driver never resets logs until the container is deleted. If you run long-living containers or verbose LLM inference servers, log files grow massive. 

Option `[7]` locates the container's physical log file path via `docker inspect` and runs:

```bash
sudo truncate -s 0 /var/lib/docker/containers/<id>/<id>-json.log
```

This instantly wipes the file on disk without stopping the container or breaking Docker's active file descriptor, then immediately starts tailing new output.

> Note: this assumes Docker's default `json-file` logging driver. With other drivers (e.g. `local` with rotation), prefer letting Docker rotate logs via `logging.options.max-size` in your compose file.

---

## 📜 License

[MIT](LICENSE) © 2026. Do whatever you want with it—just don't expend unnecessary energy doing so. 🦥
