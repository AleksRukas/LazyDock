#!/usr/bin/env bash
# ==============================================================================
# LazyDock 🦥⚓ - The Zero-Effort Docker & Compose Manager
# "Why remember docker commands when you have 10 fingers and 0 motivation?"
# ==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ORIG_DIR="$PWD"
cd "$SCRIPT_DIR" || exit 1

# Compose file resolution order:
#   1. CLI argument:  ./lazydock.sh /path/to/docker-compose.yaml
#   2. Env variable:  LAZYDOCK_COMPOSE_FILE=/path/to/docker-compose.yaml
#   3. Auto-detect:   docker-compose.yaml / docker-compose.yml next to the script
#   4. Interactive:   scan $HOME and pick one (menu [9], or automatic fallback at startup)
ARG_COMPOSE="${1:-}"
ENV_COMPOSE="${LAZYDOCK_COMPOSE_FILE:-}"

ARG_COMPOSE="${ARG_COMPOSE/#\~/$HOME}"
ENV_COMPOSE="${ENV_COMPOSE/#\~/$HOME}"
[[ -n "$ARG_COMPOSE" && "$ARG_COMPOSE" != /* ]] && ARG_COMPOSE="$ORIG_DIR/$ARG_COMPOSE"
[[ -n "$ENV_COMPOSE" && "$ENV_COMPOSE" != /* ]] && ENV_COMPOSE="$ORIG_DIR/$ENV_COMPOSE"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m' # No Color

# Helper: find compose files under a root directory (deduped by realpath)
find_compose_files() {
    local root="$1" seen=" " f rp
    while IFS= read -r f; do
        rp="$(realpath -m -- "$f" 2>/dev/null || printf '%s' "$f")"
        [[ "$seen" == *"|$rp|"* ]] && continue
        seen+="|$rp|"
        printf '%s\n' "$f"
    done < <(find "$root" -maxdepth 4 \
        \( -name node_modules -o -name .git -o -name .cache -o -name .npm -o -name .cargo -o -name .venv -o -name .docker -o -name .local -o -name vendor -o -name .obsidian \) -prune -o \
        -type f \( -name 'docker-compose.yaml' -o -name 'docker-compose.yml' -o -name 'compose.yaml' -o -name 'compose.yml' \) -print 2>/dev/null)
}

# Helper: scan $HOME for compose files and let the user pick one
# Args: $1 = "startup" (exit if nothing found/selected) or "menu" (return to main menu)
scan_and_select_compose() {
    local mode="${1:-menu}" choice
    while true; do
        print_header
        echo -e "${BOLD}Scanning $HOME for docker compose files (max depth 4)...${NC}\n"

        mapfile -t FOUND < <(find_compose_files "$HOME" | sort)

        if [ ${#FOUND[@]} -eq 0 ]; then
            echo -e "${YELLOW}No compose files found under $HOME.${NC}"
            if [ "$mode" == "startup" ]; then
                echo "Usage: $0 [path/to/docker-compose.yaml]"
                echo "   or: LAZYDOCK_COMPOSE_FILE=/path/to/docker-compose.yaml $0"
                exit 1
            fi
            pause
            return 1
        fi

        for i in "${!FOUND[@]}"; do
            printf "  ${CYAN}[%d]${NC} 🐳 %s\n" "$((i+1))" "${FOUND[$i]}"
        done
        echo ""
        echo -e "  ${CYAN}[b]${NC} Back to main menu"
        echo ""

        read -rp "Enter choice: " choice

        if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "${#FOUND[@]}" ]; then
            COMPOSE_FILE="${FOUND[$((choice-1))]}"
            return 0
        elif [ "$choice" == "b" ] || [ "$choice" == "B" ]; then
            return 1
        fi
    done
}

# Helper: print banner
print_header() {
    [ -t 1 ] && clear
    echo -e "${CYAN}${BOLD}======================================================${NC}"
    echo -e "${CYAN}${BOLD}         🦥 LazyDock - Minimum Effort Docker          ${NC}"
    echo -e "${CYAN}${BOLD}======================================================${NC}"
    echo -e "${BLUE}Project Directory:${NC} $SCRIPT_DIR"
    echo -e "${BLUE}Compose File:${NC}      $COMPOSE_FILE"
    echo ""
}

# Helper: pause and wait for enter
pause() {
    echo ""
    read -rp "Press [Enter] to return to menu..."
}

# Resolve compose file: CLI argument > env variable > auto-detect next to script
if [ -n "$ARG_COMPOSE" ]; then
    COMPOSE_FILE="$ARG_COMPOSE"
elif [ -n "$ENV_COMPOSE" ]; then
    COMPOSE_FILE="$ENV_COMPOSE"
elif [ -f "$SCRIPT_DIR/docker-compose.yaml" ]; then
    COMPOSE_FILE="$SCRIPT_DIR/docker-compose.yaml"
elif [ -f "$SCRIPT_DIR/docker-compose.yml" ]; then
    COMPOSE_FILE="$SCRIPT_DIR/docker-compose.yml"
else
    COMPOSE_FILE=""
fi

if [ -n "$COMPOSE_FILE" ] && [ ! -f "$COMPOSE_FILE" ]; then
    echo -e "${RED}✗ Compose file not found: $COMPOSE_FILE${NC}"
    echo "Usage: $0 [path/to/docker-compose.yaml]"
    echo "   or: LAZYDOCK_COMPOSE_FILE=/path/to/docker-compose.yaml $0"
    exit 1
fi

# No compose file found near the script: fall back to interactive scan of $HOME
if [ -z "$COMPOSE_FILE" ]; then
    scan_and_select_compose "startup"
fi

# Compose profiles to include (override via: export COMPOSE_PROFILES="myprofile")
PROFILES="${COMPOSE_PROFILES:-manual}"

# Helper: run docker compose against the selected compose file
dc() {
    docker compose -f "$COMPOSE_FILE" --profile "$PROFILES" "$@"
}

# 1. Drop Caches
drop_caches() {
    echo -e "\n${YELLOW}${BOLD}[*] Syncing filesystems and dropping page caches...${NC}"
    sync
    if sudo sysctl -w vm.drop_caches=3; then
        echo -e "${GREEN}✓ Cache successfully dropped.${NC}"
    else
        echo -e "${RED}✗ Failed to drop cache (sudo permission required).${NC}"
    fi
    echo ""
    echo -e "${BOLD}Current Memory Status:${NC}"
    free -h
}

# Helper: get all services defined in docker compose file
get_compose_services() {
    if [ -f "$COMPOSE_FILE" ]; then
        docker compose -f "$COMPOSE_FILE" --profile "$PROFILES" config --services 2>/dev/null \
            || sed -n '/^services:/,/^[a-z]/p' "$COMPOSE_FILE" | grep -E '^  [a-zA-Z0-9_-]+:' | tr -d ' :\r'
    fi
}

# Helper: check whether a compose service is currently running
is_service_running() {
    dc ps --services --status running 2>/dev/null | grep -qx "$1"
}

# 2. Stop running container(s)
stop_containers() {
    print_header
    echo -e "${BOLD}Select a running container to stop:${NC}\n"

    mapfile -t RUNNING_CONTAINERS < <(docker ps --format "{{.Names}}" | tr -d '\r' | sort)

    if [ ${#RUNNING_CONTAINERS[@]} -eq 0 ]; then
        echo -e "${YELLOW}No running containers found.${NC}"
        pause
        return
    fi

    for i in "${!RUNNING_CONTAINERS[@]}"; do
        printf "  [%d] %s\n" "$((i+1))" "${RUNNING_CONTAINERS[$i]}"
    done
    echo ""
    echo "  [a] Stop ALL running containers"
    echo "  [b] Back to main menu"
    echo ""

    read -rp "Enter choice: " choice

    if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "${#RUNNING_CONTAINERS[@]}" ]; then
        TARGET="${RUNNING_CONTAINERS[$((choice-1))]}"
        echo -e "\n${YELLOW}Stopping container: $TARGET...${NC}"
        docker stop "$TARGET"
        echo -e "${GREEN}✓ Container $TARGET stopped.${NC}"
        pause
    elif [ "$choice" == "a" ] || [ "$choice" == "A" ]; then
        echo -e "\n${YELLOW}Stopping all running containers...${NC}"
        docker stop "${RUNNING_CONTAINERS[@]}"
        echo -e "${GREEN}✓ All containers stopped.${NC}"
        pause
    fi
}

# 3. Start a container
start_container() {
    print_header
    echo -e "${BOLD}Select a service to start (docker compose up -d):${NC}\n"

    mapfile -t SERVICES < <(get_compose_services | sort)

    if [ ${#SERVICES[@]} -eq 0 ]; then
        echo -e "${RED}No services found in compose file.${NC}"
        pause
        return
    fi

    for i in "${!SERVICES[@]}"; do
        SVC="${SERVICES[$i]}"
        if is_service_running "$SVC"; then
            STATUS="${GREEN}[RUNNING]${NC}"
        else
            STATUS="${RED}[STOPPED]${NC}"
        fi
        printf "  [%2d] %-25s %b\n" "$((i+1))" "$SVC" "$STATUS"
    done
    echo ""
    echo "  [b] Back to main menu"
    echo ""

    read -rp "Enter choice: " choice

    if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "${#SERVICES[@]}" ]; then
        TARGET="${SERVICES[$((choice-1))]}"
        echo -e "\n${YELLOW}Starting $TARGET...${NC}"
        if dc up -d "$TARGET"; then
            echo -e "\n${GREEN}✓ $TARGET started successfully.${NC}"
        else
            echo -e "\n${RED}✗ Failed to start $TARGET.${NC}"
        fi
        pause
    fi
}

# 4. Restart a container (Stop -> Drop Cache -> Start)
restart_container() {
    print_header
    echo -e "${BOLD}Select a service to restart (Stop -> Drop Cache -> Start):${NC}\n"

    mapfile -t SERVICES < <(get_compose_services | sort)

    if [ ${#SERVICES[@]} -eq 0 ]; then
        echo -e "${RED}No services found in compose file.${NC}"
        pause
        return
    fi

    for i in "${!SERVICES[@]}"; do
        SVC="${SERVICES[$i]}"
        if is_service_running "$SVC"; then
            STATUS="${GREEN}[RUNNING]${NC}"
        else
            STATUS="${RED}[STOPPED]${NC}"
        fi
        printf "  [%2d] %-25s %b\n" "$((i+1))" "$SVC" "$STATUS"
    done
    echo ""
    echo "  [b] Back to main menu"
    echo ""

    read -rp "Enter choice: " choice

    if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "${#SERVICES[@]}" ]; then
        TARGET="${SERVICES[$((choice-1))]}"
        echo -e "\n${YELLOW}[1/3] Stopping $TARGET if running...${NC}"
        dc stop "$TARGET" 2>/dev/null

        echo -e "\n${YELLOW}[2/3] Dropping caches before launch...${NC}"
        sync
        sudo sysctl -w vm.drop_caches=3

        echo -e "\n${YELLOW}[3/3] Starting $TARGET...${NC}"
        if dc up -d "$TARGET"; then
            echo -e "\n${GREEN}✓ Restart complete for $TARGET.${NC}"
        else
            echo -e "\n${RED}✗ Failed to restart $TARGET.${NC}"
        fi
        pause
    fi
}

# 5. Recompile / Build and Start
build_and_start() {
    print_header
    echo -e "${BOLD}Select a service to rebuild and start:${NC}\n"

    mapfile -t SERVICES < <(get_compose_services | sort)

    if [ ${#SERVICES[@]} -eq 0 ]; then
        echo -e "${RED}No services found in compose file.${NC}"
        pause
        return
    fi

    for i in "${!SERVICES[@]}"; do
        printf "  [%2d] %s\n" "$((i+1))" "${SERVICES[$i]}"
    done
    echo ""
    echo "  [b] Back to main menu"
    echo ""

    read -rp "Enter choice: " choice

    if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "${#SERVICES[@]}" ]; then
        TARGET="${SERVICES[$((choice-1))]}"
        echo ""
        echo "  [1] Normal Build & Start (uses Docker layer cache)"
        echo "  [2] Clean Build & Start (--no-cache)"
        echo "  [b] Cancel"
        echo ""
        read -rp "Choose build type [1/2]: " bchoice

        if [ "$bchoice" == "1" ]; then
            echo -e "\n${YELLOW}Building and starting $TARGET...${NC}"
            dc up -d --build "$TARGET"
            echo -e "${GREEN}✓ Done.${NC}"
            pause
        elif [ "$bchoice" == "2" ]; then
            echo -e "\n${YELLOW}Clean building $TARGET (--no-cache)...${NC}"
            dc build --no-cache "$TARGET"
            echo -e "${YELLOW}Starting $TARGET...${NC}"
            dc up -d "$TARGET"
            echo -e "${GREEN}✓ Done.${NC}"
            pause
        fi
    fi
}

# Helper: stream logs continuously with auto-reconnect on container restart/EOF
stream_container_logs() {
    local clear_first="$1"
    print_header
    if [ "$clear_first" == "true" ]; then
        echo -e "${BOLD}Select container to CLEAR logs and view (Ctrl+C to return to menu):${NC}\n"
    else
        echo -e "${BOLD}Select container to view logs (Ctrl+C to return to menu):${NC}\n"
    fi

    mapfile -t ALL_CONTAINERS < <(docker ps -a --format "{{.Names}}" | tr -d '\r' | sort)

    if [ ${#ALL_CONTAINERS[@]} -eq 0 ]; then
        echo -e "${YELLOW}No containers found.${NC}"
        pause
        return
    fi

    for i in "${!ALL_CONTAINERS[@]}"; do
        printf "  [%2d] %s\n" "$((i+1))" "${ALL_CONTAINERS[$i]}"
    done
    echo ""
    echo "  [b] Back to main menu"
    echo ""

    read -rp "Enter choice: " choice

    if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "${#ALL_CONTAINERS[@]}" ]; then
        TARGET="${ALL_CONTAINERS[$((choice-1))]}"

        if [ "$clear_first" == "true" ]; then
            echo -e "\n${YELLOW}Locating log file for $TARGET...${NC}"
            LOG_PATH=$(docker inspect --format='{{.LogPath}}' "$TARGET" 2>/dev/null)

            if [ -n "$LOG_PATH" ] && [ "$LOG_PATH" != "<no value>" ]; then
                echo -e "${YELLOW}Truncating $LOG_PATH...${NC}"
                if sudo truncate -s 0 "$LOG_PATH"; then
                    echo -e "${GREEN}✓ Log file cleared successfully.${NC}"
                else
                    echo -e "${RED}✗ Failed to clear log file (sudo required).${NC}"
                fi
            else
                echo -e "${YELLOW}Notice: LogPath not available for $TARGET.${NC}"
            fi
        fi

        echo -e "\n${CYAN}Streaming logs for $TARGET (Press Ctrl+C to return to menu)...${NC}\n"

        local keep_streaming=1
        local first_attach=1
        local since_ts=""
        trap 'keep_streaming=0' INT

        while [ "$keep_streaming" -eq 1 ]; do
            if [ "$first_attach" -eq 1 ]; then
                docker logs -f --tail 100 "$TARGET"
                first_attach=0
            else
                docker logs -f --since "$since_ts" "$TARGET"
            fi

            if [ "$keep_streaming" -eq 0 ]; then
                break
            fi

            since_ts=$(date -u -d '1 second ago' +"%Y-%m-%dT%H:%M:%SZ" 2>/dev/null || date -u +"%Y-%m-%dT%H:%M:%SZ")

            if ! docker ps -a --format "{{.Names}}" | tr -d '\r' | grep -qx "$TARGET"; then
                echo -e "\n${RED}Container '$TARGET' no longer exists.${NC}"
                break
            fi

            echo -e "\n${YELLOW}[Log stream disconnected (restart/EOF) — reconnecting in 2s... (Ctrl+C to return to menu)]${NC}"
            sleep 2
        done

        trap - INT
        if [ "$keep_streaming" -eq 0 ]; then
            echo -e "\n${CYAN}Returning to menu...${NC}"
            sleep 0.4
        else
            pause
        fi
    fi
}

# 6. View logs
view_logs() {
    stream_container_logs "false"
}

# 7. Clear log and view
clear_and_view_logs() {
    stream_container_logs "true"
}

# 8. Show status
show_status() {
    print_header
    echo -e "${BOLD}=== Docker Containers ===${NC}"
    docker ps -a --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
    echo ""
    echo -e "${BOLD}=== System Memory ===${NC}"
    free -h
    pause
}

# ==============================================================================
# Main Interactive Loop
# ==============================================================================
main() {
    while true; do
        print_header
        echo -e "${BOLD}Actions:${NC}"
        echo -e "  ${CYAN}[1]${NC} 🛑 Stop running container(s)"
        echo -e "  ${CYAN}[2]${NC} 🚀 Start a container (docker compose up -d)"
        echo -e "  ${CYAN}[3]${NC} 🔄 Restart a container (Stop -> Drop Cache -> Start)"
        echo -e "  ${CYAN}[4]${NC} 🔨 Rebuild / Recompile & Start (--build)"
        echo -e "  ${CYAN}[5]${NC} 🧹 Drop Memory Caches (sync & sysctl drop_caches=3)"
        echo -e "  ${CYAN}[6]${NC} 📜 View Container Logs (-f --tail 100)"
        echo -e "  ${CYAN}[7]${NC} 🧼 Clear Container Log & Stream Fresh Logs"
        echo -e "  ${CYAN}[8]${NC} 📊 Show Status (Containers & Memory)"
        echo -e "  ${CYAN}[9]${NC} 📂 Scan for Compose Files (pick a different one)"
        echo -e "  ${CYAN}[q]${NC} 🚪 Exit"
        echo ""
        read -rp "Enter your choice [1-9 or q]: " option

        case "$option" in
            1) stop_containers ;;
            2) start_container ;;
            3) restart_container ;;
            4) build_and_start ;;
            5) drop_caches; pause ;;
            6) view_logs ;;
            7) clear_and_view_logs ;;
            8) show_status ;;
            9) scan_and_select_compose "menu" ;;
            q|Q)
                echo -e "\n${GREEN}Exiting. Stay lazy! 🦥${NC}\n"
                exit 0 
                ;;
            *) 
                echo -e "${RED}Invalid choice.${NC}"
                sleep 1 
                ;;
        esac
    done
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main
fi
