#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# ЕДИНЫЙ ПОСТ-УСТАНОВОЧНЫЙ СКРИПТ FEDORA KDE (ACER NITRO V15-51)
# ВНИМАНИЕ: Скрипт создан автором под собственные нужды и конкретное железо
# (Acer Nitro V15-51). Автор не несёт ответственности за последствия его использования.
# ==============================================================================

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
RED='\033[0;31m'
NC='\033[0m'
DIM='\033[2m'

if [[ ! -r /dev/tty || ! -w /dev/tty ]]; then
    echo -e "${RED}Ошибка: требуется интерактивный терминал (TTY).${NC}" >&2
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SELF_SCRIPT="${SCRIPT_DIR}/$(basename "${BASH_SOURCE[0]}")"
PARENT_PID=$$
SUDO_PID=""
TMP_TAR=""
TMP_ZIP=""
WORK_BASE=""

# --- 1. ОБЩИЕ ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ ---

resolve_target_user() {
    local candidate="${SUDO_USER:-${USER:-$(id -un)}}"
    if [[ "$candidate" == "root" ]]; then
        local login_user
        login_user="$(logname 2>/dev/null || true)"
        [[ -n "$login_user" && "$login_user" != "root" ]] && candidate="$login_user"
    fi
    printf '%s' "$candidate"
}

TARGET_USER="$(resolve_target_user)"
if [[ "$TARGET_USER" == "root" ]] || ! id "$TARGET_USER" >/dev/null 2>&1; then
    echo -e "${RED}Ошибка: запустите скрипт от имени обычного пользователя (не root).${NC}" >&2
    exit 1
fi

USER_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
if [[ -z "$USER_HOME" || ! -d "$USER_HOME" ]]; then
    echo -e "${RED}Ошибка: не удалось определить домашний каталог пользователя ${TARGET_USER}.${NC}" >&2
    exit 1
fi

run_as_user() {
    if [[ "$(id -un)" == "$TARGET_USER" ]]; then
        "$@"
    elif command -v runuser >/dev/null 2>&1; then
        runuser -u "$TARGET_USER" -- "$@"
    elif command -v su >/dev/null 2>&1; then
        su -s /bin/bash "$TARGET_USER" -c "$(printf "%q " "$@")"
    else
        sudo -u "$TARGET_USER" "$@"
    fi
}

format_duration() {
    local total=$1
    local m=$(( total / 60 )) s=$(( total % 60 ))
    if [[ $m -gt 0 ]]; then printf '%dм %dс' "$m" "$s"; else printf '%dс' "$s"; fi
}

repeat_char() {
    local ch="$1" count="$2" out="" i=0
    while [[ $i -lt $count ]]; do out+="$ch"; ((++i)); done
    printf '%s' "$out"
}

H_LINE="$(repeat_char '─' 74)"

wait_for_dnf_lock() {
    local max_wait=120 dnf_wait=0
    while pgrep -x "dnf" >/dev/null 2>&1 || pgrep -x "dnf5" >/dev/null 2>&1; do
        if [[ $dnf_wait -ge $max_wait ]]; then
            echo -e "${RED}Ошибка: пакетный менеджер DNF5 занят более ${max_wait} сек.${NC}" >&2
            return 1
        fi
        echo -e "${YELLOW}Ожидание освобождения DNF5 (${dnf_wait}/${max_wait}с)...${NC}"
        sleep 3
        dnf_wait=$((dnf_wait + 3))
    done
}

check_network() {
    local fed_rel attempt
    fed_rel="$(rpm -E %fedora 2>/dev/null || echo 45)"
    for attempt in 1 2 3; do
        if curl -fsI --connect-timeout 5 --max-time 10 "https://mirrors.fedoraproject.org/metalink?repo=fedora-${fed_rel}&arch=x86_64" >/dev/null 2>&1 || \
           ping -c 1 -W 3 fedoraproject.org >/dev/null 2>&1; then
            return 0
        fi
        [[ $attempt -lt 3 ]] && sleep 3
    done
    echo -e "${RED}Ошибка: нет подключения к интернету.${NC}" >&2
    return 1
}

check_secure_boot() {
    if command -v mokutil >/dev/null 2>&1; then
        if mokutil --sb-state 2>/dev/null | grep -i "enabled" >/dev/null; then
            echo -e "${YELLOW}[!] ВНИМАНИЕ: В BIOS/UEFI включён Secure Boot!${NC}"
            echo -e "${YELLOW}    Сторонние модули ядра (nvidia и linuwu_sense) не смогут загрузиться без подписи.${NC}"
            echo -e "${YELLOW}    Рекомендуется отключить Secure Boot в настройках BIOS/UEFI.${NC}\n"
        fi
    fi
}

check_ac_power() {
    local on_ac=0 ps_dir
    for ps_dir in /sys/class/power_supply/*; do
        [[ -d "$ps_dir" ]] || continue
        if [[ -f "$ps_dir/type" && "$(cat "$ps_dir/type" 2>/dev/null)" == "Mains" ]]; then
            [[ -f "$ps_dir/online" && "$(cat "$ps_dir/online" 2>/dev/null)" == "1" ]] && { on_ac=1; break; }
        fi
    done
    if [[ $on_ac -eq 0 ]] && ls /sys/class/power_supply/BAT* >/dev/null 2>&1; then
        echo -e "${YELLOW}[!] Ноутбук работает от АКБ. Рекомендуется подключить блок питания.${NC}"
    fi
}

run_inhibited() {
    if command -v systemd-inhibit >/dev/null 2>&1; then
        systemd-inhibit --what=idle:sleep:handle-lid-switch --who="Fedora Setup" --why="Update and driver compilation" --mode=block "$@"
    else
        "$@"
    fi
}

backup_user_file() {
    local f="$1"
    if [[ -f "$f" && ! -e "${f}.pre-nitro.bak" ]]; then
        run_as_user cp -p "$f" "${f}.pre-nitro.bak" 2>/dev/null || true
    fi
}

backup_root_file() {
    local f="$1"
    if sudo test -f "$f" && ! sudo test -e "${f}.pre-nitro.bak"; then
        sudo cp -p "$f" "${f}.pre-nitro.bak" 2>/dev/null || true
    fi
}

ensure_local_repo() {
    local docs_base="$USER_HOME/Документы"
    [[ -d "$docs_base" ]] || [[ ! -d "$USER_HOME/Documents" ]] || docs_base="$USER_HOME/Documents"
    local repo_target="${docs_base}/Fedora"
    if [[ ! -d "$repo_target" && ! -d "$USER_HOME/Fedora" ]]; then
        run_as_user mkdir -p "$docs_base"
        if run_as_user env GIT_TERMINAL_PROMPT=0 timeout 30 git clone --depth=1 https://github.com/Slemen/Fedora.git "$repo_target" >/dev/null 2>&1; then
            echo -e "${CYAN}[i] Локальная копия скриптов сохранена в ${repo_target}.${NC}"
        else
            echo -e "${YELLOW}[!] Не удалось клонировать репозиторий в ${repo_target} (продолжаем без локальной копии).${NC}"
        fi
    fi
}

stop_sudo_keepalive() {
    if [[ -n "$SUDO_PID" ]]; then
        pkill -P "$SUDO_PID" 2>/dev/null || true
        kill "$SUDO_PID" 2>/dev/null || true
        SUDO_PID=""
    fi
}

init_sudo_keepalive() {
    sudo -v
    if [[ -z "$SUDO_PID" ]] || ! kill -0 "$SUDO_PID" 2>/dev/null; then
        ( while kill -0 "$PARENT_PID" 2>/dev/null; do sleep 50; sudo -n true 2>/dev/null || exit 0; done ) </dev/null >/dev/null 2>&1 &
        SUDO_PID=$!
    fi
}

on_exit() {
    [[ -n "$TMP_TAR" ]] && rm -f "$TMP_TAR"
    [[ -n "$TMP_ZIP" ]] && rm -f "$TMP_ZIP"
    if [[ -n "$WORK_BASE" && -d "$WORK_BASE" ]]; then
        rm -rf "$WORK_BASE" 2>/dev/null || sudo -n rm -rf "$WORK_BASE" 2>/dev/null || true
    fi
    stop_sudo_keepalive
}
trap on_exit EXIT

# --- 2. ПЕРЕЗАГРУЗКА И СТАТУСЫ ИНТЕРФЕЙСА ---

get_power_info() {
    local on_ac=0 bat_cap="" ps_dir p_type
    for ps_dir in /sys/class/power_supply/*; do
        [[ -d "$ps_dir" ]] || continue
        p_type="$(cat "$ps_dir/type" 2>/dev/null || true)"
        if [[ "$p_type" == "Mains" ]]; then
            [[ "$(cat "$ps_dir/online" 2>/dev/null || true)" == "1" ]] && on_ac=1
        elif [[ "$p_type" == "Battery" && -z "$bat_cap" ]]; then
            bat_cap="$(cat "$ps_dir/capacity" 2>/dev/null || true)"
        fi
    done
    if [[ $on_ac -eq 1 ]]; then
        printf "${GREEN}СЕТЬ%s${NC}" "${bat_cap:+ (${bat_cap}%)}"
    elif [[ -n "$bat_cap" ]]; then
        printf "${YELLOW}АКБ (%s%%)${NC}" "$bat_cap"
    else
        printf "${RED}н/д${NC}"
    fi
}

get_snapper_info() {
    [[ -f /etc/snapper/configs/root ]] || { printf "${YELLOW}нет${NC}"; return 0; }
    if sudo -n true >/dev/null 2>&1; then
        local last_line; last_line="$(sudo -n snapper -c root list 2>/dev/null | awk -F'[|│]' 'NR>2 && $1 !~ /^[[:space:]]*0[[:space:]]*$/ {line=$0} END{print line}' || true)"
        if [[ -n "$last_line" ]]; then
            local snap_num
            snap_num="$(awk -F'[|│]' '{gsub(/^[[:space:]]+|[[:space:]]+$/, "", $1); print $1}' <<< "$last_line")"
            printf "${GREEN}#%s${NC}" "$snap_num"
            return 0
        fi
        printf "${YELLOW}нет${NC}"; return 0
    fi
    printf "${GREEN}активен${NC}"
}

notify_reboot_required() {
    local msg="${1:-Для применения изменений требуется перезагрузка ноутбука.}"
    echo -e "\n${DIM}${H_LINE}${NC}"
    echo -e "${YELLOW}  [!] ${msg}${NC}"
    echo -e "${YELLOW}      Перезагрузитесь через меню KDE (Пуск) или пункт 5 этого меню.${NC}"
    echo -e "${DIM}${H_LINE}${NC}"
    read -rp "Нажмите Enter для возврата в меню..." </dev/tty || true
}

graceful_reboot() {
    local target_uid; target_uid="$(id -u "$TARGET_USER" 2>/dev/null || true)"
    if [[ -n "$target_uid" && -S "/run/user/${target_uid}/bus" ]] && command -v qdbus6 >/dev/null 2>&1; then
        local dbus_addr="unix:path=/run/user/${target_uid}/bus"
        if run_as_user env XDG_RUNTIME_DIR="/run/user/${target_uid}" DBUS_SESSION_BUS_ADDRESS="$dbus_addr" \
            qdbus6 org.kde.Shutdown /Shutdown logoutAndReboot >/dev/null 2>&1; then
            echo -e "${GREEN}Команда мягкой перезагрузки отправлена в KDE Plasma...${NC}"
            exit 0
        fi
    fi
    systemctl reboot --no-ask-password 2>/dev/null || sudo reboot
}

# --- 3. ХЕЛПЕРЫ СИСТЕМЫ И ДРАЙВЕРОВ ---

has_rpmfusion_repo() {
    local repo_file
    { dnf5 repolist --enabled 2>/dev/null || dnf repolist --enabled 2>/dev/null || true; } | grep -iE 'rpmfusion-(free|nonfree)' >/dev/null && return 0
    for repo_file in /etc/yum.repos.d/rpmfusion-*.repo /usr/share/dnf5/repos.d/rpmfusion-*.repo; do
        [[ -f "$repo_file" ]] && grep -qE '^[[:space:]]*enabled[[:space:]]*=[[:space:]]*1([[:space:]]|$)' "$repo_file" 2>/dev/null && return 0
    done
    return 1
}

has_nvidia_ko_for_kver() {
    local kver="$1"
    local mod_dir="/lib/modules/${kver}"
    [[ -d "$mod_dir" ]] || return 1
    [[ -n "$(find "$mod_dir" -maxdepth 5 -name "nvidia.ko*" 2>/dev/null | head -n 1 || true)" ]]
}

find_akmod_fail_log() {
    local kver="$1"
    [[ -d /var/cache/akmods ]] || return 0
    find /var/cache/akmods -maxdepth 3 -type f -mmin -15 \( -path "*nvidia*${kver}*fail*" -o -name "nitro-build-${kver}.log" \) 2>/dev/null | head -n 1 || true
}

wait_nvidia_akmod() {
    local max_wait=120 ticks=0 max_ticks=$(( 120 * 5 )) elapsed=0
    local running_kver latest_kver target_kver kver_short
    running_kver="$(uname -r)"
    latest_kver="$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-core 2>/dev/null | sort -V | tail -n 1 || true)"
    target_kver="${latest_kver:-$running_kver}"
    kver_short="${target_kver%.x86_64}"

    sudo rm -f "/var/cache/akmods/nitro-build-${target_kver}.log" 2>/dev/null || true
    sleep 3
    local initial_busy=0 initial_built=0
    pgrep -f "(^|[[:space:]/])(akmods|akmodsbuild|kmodbuild|rpmbuild)([[:space:]]|$)" >/dev/null 2>&1 && initial_busy=1
    (rpm -q --whatprovides "kmod-nvidia-${target_kver}" >/dev/null 2>&1 || has_nvidia_ko_for_kver "$target_kver") && initial_built=1

    if [[ $initial_built -eq 0 && $initial_busy -eq 0 ]] && command -v akmods >/dev/null 2>&1; then
        sudo mkdir -p /var/cache/akmods
        sudo find /var/cache/akmods -maxdepth 3 -type f -name "*nvidia*${target_kver}*fail*" -delete 2>/dev/null || true
        sudo sh -c 'akmods --kernels "$1" >"$2" 2>&1' _ "$target_kver" "/var/cache/akmods/nitro-build-${target_kver}.log" &
    fi

    local spin_chars=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
    local spin_len=${#spin_chars[@]}
    local busy=0 built=0 fail_logs="" phase="подготовка   "

    while [[ $ticks -lt $max_ticks ]]; do
        elapsed=$(( ticks / 5 ))
        if (( ticks % 5 == 0 )); then
            busy=0; built=0
            pgrep -f "(^|[[:space:]/])(akmods|akmodsbuild|kmodbuild|rpmbuild)([[:space:]]|$)" >/dev/null 2>&1 && busy=1
            (rpm -q --whatprovides "kmod-nvidia-${target_kver}" >/dev/null 2>&1 || has_nvidia_ko_for_kver "$target_kver") && built=1
            fail_logs="$(find_akmod_fail_log "$target_kver")"

            if [[ $built -eq 1 && $busy -eq 1 ]]; then
                phase="финализация  "
            elif pgrep -f "(^|[[:space:]/])(cc1|gcc|clang|ld|make)([[:space:]]|$)" >/dev/null 2>&1; then
                phase="компиляция   "
            elif [[ $busy -eq 1 ]]; then
                phase="упаковка kmod"
            else
                phase="проверка     "
            fi

            if [[ $built -eq 0 && -n "$fail_logs" && $busy -eq 0 ]]; then
                printf "\r  ${RED}✗ Ошибка сборки akmods. Хвост %s:\033[K${NC}\n" "$fail_logs"
                tail -n 15 "$fail_logs" 2>/dev/null || true
                return 1
            fi
            if [[ $built -eq 0 && $busy -eq 0 && $elapsed -ge 15 ]]; then
                printf "\r  ${RED}✗ Сборка akmods завершилась, но модуль NVIDIA для ядра %s не найден.\033[K${NC}\n" "$target_kver"
                return 1
            fi
            if [[ $built -eq 1 && $busy -eq 0 && $elapsed -ge 5 ]]; then
                printf "\r  ${GREEN}✔${NC} Модуль NVIDIA (%s) собран за ${GREEN}%dс${NC}\033[K\n" "$kver_short" "$elapsed"
                return 0
            fi
        fi

        local sp_icon="${spin_chars[$(( ticks % spin_len ))]}"
        local pulse_pos=$(( ticks % 10 )) bar="" idx
        for idx in 0 1 2 3 4 5 6 7 8 9; do
            if [[ $idx -eq $pulse_pos || $idx -eq $(( (pulse_pos + 1) % 10 )) ]]; then
                bar+="${CYAN}━${NC}"
            else
                bar+="${DIM}─${NC}"
            fi
        done
        printf "\r  ${CYAN}%s${NC} NVIDIA ${DIM}(%s)${NC} · %s  %b  ${YELLOW}%3dс${NC} ${DIM}/ %dс${NC}\033[K" \
            "$sp_icon" "$kver_short" "$phase" "$bar" "$elapsed" "$max_wait"
        sleep 0.2
        ((++ticks))
    done

    if rpm -q --whatprovides "kmod-nvidia-${target_kver}" >/dev/null 2>&1 || has_nvidia_ko_for_kver "$target_kver"; then
        printf "\r  ${GREEN}✔${NC} Модуль NVIDIA (%s) собран за ${GREEN}%dс${NC}\033[K\n" "$kver_short" "$elapsed"
        return 0
    fi

    printf "\r  ${RED}✗ Превышен таймаут (%d сек): модуль NVIDIA для ядра %s не собран. Проверьте /var/cache/akmods/.\033[K${NC}\n" "$max_wait" "$target_kver" >&2
    return 1
}

configure_locale_and_timezone() {
    if ! rpm -q glibc-langpack-uk glibc-langpack-ru >/dev/null 2>&1; then
        sudo dnf install -y glibc-langpack-uk glibc-langpack-ru
    fi
    local locales; locales="$(localectl list-locales 2>/dev/null || true)"

    if grep -qiE '^uk_UA\.utf-?8$' <<< "$locales"; then
        sudo localectl set-locale LANG="ru_RU.UTF-8" LC_NUMERIC="uk_UA.UTF-8" LC_MONETARY="uk_UA.UTF-8" \
            LC_PAPER="uk_UA.UTF-8" LC_NAME="uk_UA.UTF-8" LC_ADDRESS="uk_UA.UTF-8" \
            LC_TELEPHONE="uk_UA.UTF-8" LC_MEASUREMENT="uk_UA.UTF-8"
    else
        sudo localectl set-locale LANG="ru_RU.UTF-8"
    fi
    if [[ -f /etc/locale.conf ]]; then sudo sed -i '/^LC_TIME=/d' /etc/locale.conf; fi
    sudo timedatectl set-timezone "Europe/Kyiv"

    run_as_user mkdir -p "$USER_HOME/.config"
    backup_user_file "$USER_HOME/.config/plasma-localerc"
    run_as_user tee "$USER_HOME/.config/plasma-localerc" >/dev/null <<'EOF'
[Formats]
LANG=ru_RU.UTF-8
LC_NUMERIC=uk_UA.UTF-8
LC_MONETARY=uk_UA.UTF-8
LC_PAPER=uk_UA.UTF-8
LC_NAME=uk_UA.UTF-8
LC_ADDRESS=uk_UA.UTF-8
LC_TELEPHONE=uk_UA.UTF-8
LC_MEASUREMENT=uk_UA.UTF-8

[Translations]
LANGUAGE=ru:uk:en_US
EOF
}

configure_snapper_dnf_hook() {
    sudo tee /usr/local/bin/dnf-snapper-pre >/dev/null <<'EOF'
#!/bin/bash
snapper -c root create -t pre -p -c number -d "dnf transaction" > /run/snapper-dnf-pre
EOF
    sudo tee /usr/local/bin/dnf-snapper-post >/dev/null <<'EOF'
#!/bin/bash
[ -s /run/snapper-dnf-pre ] || exit 0
snapper -c root create -t post --pre-number "$(cat /run/snapper-dnf-pre)" -c number -d "dnf transaction"
rm -f /run/snapper-dnf-pre
EOF
    sudo chmod 755 /usr/local/bin/dnf-snapper-pre /usr/local/bin/dnf-snapper-post
    if command -v restorecon >/dev/null 2>&1; then
        sudo restorecon -F /usr/local/bin/dnf-snapper-pre /usr/local/bin/dnf-snapper-post || true
    fi

    sudo mkdir -p /etc/dnf/libdnf5-plugins/actions.d
    sudo tee /etc/dnf/libdnf5-plugins/actions.d/snapper.actions >/dev/null <<'EOF'
pre_transaction::::/usr/local/bin/dnf-snapper-pre
post_transaction::::/usr/local/bin/dnf-snapper-post
EOF
}

install_btrfs_assistant() {
    local ba_ver="3.1.0"
    local installed_rpm_ver="" repo_ba_ver=""

    if rpm -q btrfs-assistant >/dev/null 2>&1; then
        installed_rpm_ver="$(rpm -q --qf '%{VERSION}\n' btrfs-assistant 2>/dev/null | head -n 1 || true)"
        if [[ -n "$installed_rpm_ver" && "$(printf '%s\n3.0.0\n' "$installed_rpm_ver" | sort -V | head -n 1)" == "3.0.0" ]]; then
            echo -e "${GREEN}✔ Btrfs Assistant ${installed_rpm_ver} уже установлен.${NC}"
            return 0
        fi
    elif command -v btrfs-assistant >/dev/null 2>&1 && \
         [[ -x /usr/lib/btrfs-assistant/btrfs-assistant-helper || -x /usr/libexec/btrfs-assistant/btrfs-assistant-helper ]]; then
        echo -e "${GREEN}✔ Btrfs Assistant 3.x (rootless) уже установлен.${NC}"
        return 0
    fi

    repo_ba_ver="$(dnf repoquery -q --latest-limit=1 --queryformat='%{version}\n' btrfs-assistant 2>/dev/null | sort -V | tail -n 1 || true)"
    if [[ -n "$repo_ba_ver" && "$(printf '%s\n3.0.0\n' "$repo_ba_ver" | sort -V | head -n 1)" == "3.0.0" ]]; then
        sudo dnf install -y btrfs-assistant
        return 0
    fi

    echo -e "${CYAN}[i] В репозиториях Fedora доступна только версия ${repo_ba_ver:-2.2}; собираем официальный Btrfs Assistant ${ba_ver}...${NC}"
    if rpm -q btrfs-assistant >/dev/null 2>&1; then
        sudo dnf remove -y --no-autoremove btrfs-assistant
    fi

    local build_deps=(cmake gcc-c++ btrfs-progs-devel qt6-qtbase-devel qt6-qtsvg-devel qt6-qttools-devel)
    local added_deps=() dep
    for dep in "${build_deps[@]}"; do
        rpm -q "$dep" >/dev/null 2>&1 || added_deps+=("$dep")
    done
    if [[ ${#added_deps[@]} -gt 0 ]]; then
        sudo dnf install -y "${added_deps[@]}"
    fi

    WORK_BASE="$(mktemp -d /tmp/ba_build.XXXXXX)"
    local ba_tar="${WORK_BASE}/btrfs-assistant-${ba_ver}.tar.gz"
    curl -fL --progress-bar --connect-timeout 10 --max-time 180 --retry 2 --retry-delay 2 \
        "https://gitlab.com/btrfs-assistant/btrfs-assistant/-/archive/${ba_ver}/btrfs-assistant-${ba_ver}.tar.gz" -o "$ba_tar"
    tar -xzf "$ba_tar" -C "$WORK_BASE"

    cmake -B "${WORK_BASE}/build" -S "${WORK_BASE}/btrfs-assistant-${ba_ver}" \
        -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_INSTALL_SYSCONFDIR=/etc -DCMAKE_BUILD_TYPE=Release
    cmake --build "${WORK_BASE}/build" -j"$(nproc)"
    sudo cmake --install "${WORK_BASE}/build"
    rm -rf "$WORK_BASE"; WORK_BASE=""

    if [[ ${#added_deps[@]} -gt 0 ]]; then
        sudo dnf remove -y "${added_deps[@]}" 2>/dev/null || true
    fi

    if command -v restorecon >/dev/null 2>&1; then
        sudo restorecon -RF /usr/bin/btrfs-assistant /usr/lib/btrfs-assistant \
            /usr/lib/systemd/system/btrfs-assistant-helper.service \
            /usr/share/dbus-1 /usr/share/polkit-1 /etc/btrfs-assistant.conf 2>/dev/null || true
    fi
    sudo systemctl daemon-reload
    sudo systemctl reload dbus-broker 2>/dev/null || sudo systemctl reload dbus 2>/dev/null || true
    sudo update-desktop-database /usr/share/applications 2>/dev/null || true
}

# --- 4. ЭТАПЫ НАСТРОЙКИ ---

step_1_base_and_nvidia() {
    echo -e "${DIM}${H_LINE}${NC}"
    echo -e "${CYAN}  ЭТАП 1: БАЗОВАЯ НАСТРОЙКА, NVIDIA И ТВИКИ (ACER NITRO V15-51)       ${NC}"
    echo -e "${DIM}${H_LINE}${NC}"
    check_secure_boot
    check_network
    local free_mb; free_mb=$(df -P -BM / | awk 'NR==2{gsub("M","",$4); print $4}')
    if [[ "${free_mb:-0}" -lt 3072 ]]; then
        echo -e "${RED}Ошибка: на / свободно менее 3 ГБ (${free_mb:-0} МБ).${NC}" >&2
        return 1
    fi

    check_ac_power
    wait_for_dnf_lock
    init_sudo_keepalive
    local start_ts=$SECONDS

    echo -e "\n${YELLOW}[1/7] Настройка DNF5 ([main], defaultyes, IPv4, 5 потоков)...${NC}"
    sudo dnf5 config-manager setopt defaultyes=True ip_resolve=4 max_parallel_downloads=5

    echo -e "\n${YELLOW}[2/7] Подключение RPM Fusion (Free и Nonfree)...${NC}"
    if ! has_rpmfusion_repo; then
        local fedora_ver; fedora_ver=$(rpm -E %fedora)
        sudo dnf install -y \
            "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${fedora_ver}.noarch.rpm" \
            "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${fedora_ver}.noarch.rpm"
        sudo dnf install -y rpmfusion-free-appstream-data rpmfusion-nonfree-appstream-data || true
    else
        echo -e "${GREEN}✔ RPM Fusion уже подключён.${NC}"
    fi

    echo -e "\n${YELLOW}[3/7] Локаль, часовой пояс, обновление и Snapper...${NC}"
    configure_locale_and_timezone
    run_inhibited sudo dnf upgrade -y --refresh
    sudo dnf install -y snapper libdnf5-plugin-actions git
    if ! sudo dnf install -y ntsync-autoload; then
        echo -e "${YELLOW}[!] Не удалось установить ntsync-autoload — пункт 7 диагностики может дать FAIL.${NC}"
    fi
    install_btrfs_assistant
    ensure_local_repo

    if [[ ! -f /etc/snapper/configs/root ]]; then
        sudo snapper -c root create-config /
        if command -v restorecon >/dev/null 2>&1; then sudo restorecon -F /.snapshots 2>/dev/null || true; fi
    fi
    sudo snapper -c root set-config SYNC_ACL=yes TIMELINE_CREATE=no NUMBER_CLEANUP=yes NUMBER_LIMIT=10 NUMBER_LIMIT_IMPORTANT=5 EMPTY_PRE_POST_CLEANUP=yes
    local cur_allow
    cur_allow="$(sudo snapper -c root get-config 2>/dev/null | awk '/^[[:space:]]*ALLOW_USERS[[:space:]]*[|│]/{sub(/^[^|│]*[|│]/, "");gsub(/"/, "");gsub(/,/, " ");gsub(/^[[:space:]]+|[[:space:]]+$/, "");gsub(/[[:space:]]+/, " ");print; exit}' || true)"
    if [[ " $cur_allow " != *" ${TARGET_USER} "* ]]; then
        sudo snapper -c root set-config ALLOW_USERS="${cur_allow:+${cur_allow} }${TARGET_USER}"
    fi
    sudo systemctl enable --now snapper-cleanup.timer
    sudo systemctl enable --now fstrim.timer 2>/dev/null || true
    sudo systemctl disable --now snapper-timeline.timer 2>/dev/null || true
    configure_snapper_dnf_hook

    echo -e "\n${YELLOW}[4/7] Установка драйвера NVIDIA, Power/Sleep, CUDA, Vulkan и intel-media-driver...${NC}"
    run_inhibited sudo dnf install -y \
        kernel-devel akmod-nvidia xorg-x11-drv-nvidia-power xorg-x11-drv-nvidia-cuda xorg-x11-drv-nvidia-libs.i686 \
        vulkan-loader vulkan-loader.i686 mesa-vulkan-drivers.i686 vulkan-tools mesa-demos intel-media-driver libva-utils
    sudo dnf mark user akmod-nvidia
    sudo mkdir -p /etc/systemd/system/nvidia-powerd.service.d
    sudo tee /etc/systemd/system/nvidia-powerd.service.d/override.conf > /dev/null << 'EOF'
[Service]
SuccessExitStatus=1
EOF
    sudo systemctl daemon-reload
    sudo systemctl reset-failed nvidia-powerd.service 2>/dev/null || true
    sudo systemctl enable nvidia-suspend.service nvidia-hibernate.service nvidia-resume.service nvidia-powerd.service 2>/dev/null || true
    if ! rpm -q intel-vpl-gpu-rt >/dev/null 2>&1 && dnf info intel-vpl-gpu-rt >/dev/null 2>&1; then
        sudo dnf install -y intel-vpl-gpu-rt
    fi
    wait_nvidia_akmod

    echo -e "\n${YELLOW}[5/7] Применение ядерных твиков sysctl (CAKE + BBR) и Wi-Fi...${NC}"
    sudo tee /etc/modules-load.d/network-tuning.conf > /dev/null << 'EOF'
tcp_bbr
sch_cake
EOF
    sudo modprobe -a tcp_bbr sch_cake

    sudo tee /etc/sysctl.d/99-nitro-tweaks.conf > /dev/null << 'EOF'
vm.swappiness = 180
vm.max_map_count = 2147483642
vm.vfs_cache_pressure = 50
vm.compaction_proactiveness = 0
kernel.nmi_watchdog = 0
kernel.split_lock_mitigate = 0
net.core.default_qdisc = cake
net.ipv4.tcp_congestion_control = bbr
EOF
    sudo sysctl --system

    sudo mkdir -p /etc/NetworkManager/conf.d
    echo -e "[connection]\nwifi.powersave = 2" | sudo tee /etc/NetworkManager/conf.d/wifi-powersave-off.conf > /dev/null

    echo -e "\n${YELLOW}[6/7] Ограничение системных логов journald (150 МБ)...${NC}"
    sudo mkdir -p /etc/systemd/journald.conf.d
    echo -e "[Journal]\nSystemMaxUse=150M\nRuntimeMaxUse=50M" | sudo tee /etc/systemd/journald.conf.d/99-size-limit.conf > /dev/null
    sudo systemctl restart systemd-journald

    echo -e "\n${YELLOW}[7/7] Блокировка аппаратного таймера iTCO_wdt...${NC}"
    sudo tee /etc/modprobe.d/watchdog.conf > /dev/null << 'EOF'
blacklist iTCO_wdt
blacklist iTCO_vendor_support
install iTCO_wdt /bin/true
install iTCO_vendor_support /bin/true
EOF
    sudo modprobe -r iTCO_wdt iTCO_vendor_support 2>/dev/null || true
    if sudo grubby --info=ALL 2>/dev/null | grep "iTCO_wdt" >/dev/null || \
       sudo grep -rqs "iTCO_wdt" /boot/loader/entries/ 2>/dev/null; then
        sudo grubby --update-kernel=ALL --remove-args="modprobe.blacklist=iTCO_wdt,iTCO_vendor_support"
    fi
    if rpm -q akmod-nvidia >/dev/null 2>&1 && \
       ! sudo grubby --info=DEFAULT 2>/dev/null | grep "modprobe.blacklist=nouveau" >/dev/null; then
        sudo grubby --update-kernel=ALL --args="modprobe.blacklist=nouveau,nova_core"
    fi

    local nv_ver net_algo tz_now repo_inf="не клонирован" snap_num snap_info
    nv_ver="$(rpm -q --queryformat '%{VERSION}-%{RELEASE}' akmod-nvidia 2>/dev/null || echo 'не установлен')"
    net_algo="$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || echo 'n/a') + $(sysctl -n net.core.default_qdisc 2>/dev/null || echo 'n/a')"
    tz_now="$(timedatectl show --property=Timezone --value 2>/dev/null || echo 'n/a')"
    if [[ -d "$USER_HOME/Документы/Fedora/.git" ]]; then repo_inf="$USER_HOME/Документы/Fedora"
    elif [[ -d "$USER_HOME/Documents/Fedora/.git" ]]; then repo_inf="$USER_HOME/Documents/Fedora"
    elif [[ -d "$USER_HOME/Fedora/.git" ]]; then repo_inf="$USER_HOME/Fedora"; fi
    snap_num="$(sudo -n snapper -c root list 2>/dev/null | awk -F'[|│]' 'NR>2 && $1 !~ /^[[:space:]]*0[[:space:]]*$/ {n=$1} END{gsub(/ /,"",n); print n}' || true)"
    if [[ -n "$snap_num" ]]; then snap_info="последний снимок: #${snap_num}"; else snap_info="снимков пока нет (создайте в Btrfs Assistant)"; fi

    echo -e "\n${GREEN}✔ Этап 1 успешно завершён за $(format_duration $(( SECONDS - start_ts ))).${NC}"
    echo -e "${CYAN}  Сводка Этапа 1:${NC}"
    echo -e "    • Драйвер NVIDIA : akmod-nvidia ${nv_ver}"
    echo -e "    • Сеть и время   : ${net_algo} | TZ: ${tz_now}"
    echo -e "    • Репо и Snapper : ${repo_inf} | ${snap_info}"
}

step_2_software_and_env() {
    echo -e "${DIM}${H_LINE}${NC}"
    echo -e "${CYAN}  ЭТАП 2: КОДЕКИ, STEAM, NVGAME И ТЕРМИНАЛ (NITRO V15-51)             ${NC}"
    echo -e "${DIM}${H_LINE}${NC}"
    check_network
    if ! has_rpmfusion_repo; then
        echo -e "${RED}Ошибка: репозитории RPM Fusion не подключены. Сначала выполните Этап 1.${NC}" >&2
        return 1
    fi
    wait_for_dnf_lock
    init_sudo_keepalive
    local start_ts=$SECONDS

    echo -e "\n${YELLOW}[1/5] Установка полных кодеков FFmpeg, GStreamer и VA-API...${NC}"
    if ! rpm -q ffmpeg >/dev/null 2>&1; then
        if rpm -q ffmpeg-free >/dev/null 2>&1; then
            sudo dnf swap -y --setopt=allow_vendor_change=1 ffmpeg-free ffmpeg --allowerasing
        else
            sudo dnf install -y ffmpeg
        fi
    fi
    sudo dnf install -y --setopt=allow_vendor_change=1 gstreamer1-plugins-bad-freeworld gstreamer1-plugins-ugly gstreamer1-plugin-libav libfreeaptx libldac fdk-aac
    sudo dnf install -y libva-nvidia-driver 2>/dev/null || true

    echo -e "\n${YELLOW}[2/5] Установка Steam, превью, утилит и словарей...${NC}"
    sudo dnf install -y steam fish kate android-tools hunspell-ru unzip \
        ffmpegthumbs kdegraphics-thumbnailers gh
    sudo dnf install -y nano-default-editor 2>/dev/null || sudo dnf install -y nano 2>/dev/null || true
    ensure_local_repo

    local steam_desktop="$USER_HOME/.local/share/applications/steam.desktop"
    local steam_changed=0
    if [[ ! -f "$steam_desktop" ]]; then
        run_as_user mkdir -p "$USER_HOME/.local/share/applications"
        run_as_user tee "$steam_desktop" > /dev/null << 'EOF'
[Desktop Entry]
Name=Steam
Comment=Application for managing and playing games on Steam
Exec=/usr/bin/steam %U
Icon=steam
Terminal=false
Type=Application
Categories=Network;FileTransfer;Game;
MimeType=x-scheme-handler/steam;x-scheme-handler/steamlink;
PrefersNonDefaultGPU=false
EOF
        steam_changed=1
    elif ! grep -qE '^PrefersNonDefaultGPU=false$' "$steam_desktop"; then
        backup_user_file "$steam_desktop"
        if grep -qE '^PrefersNonDefaultGPU=' "$steam_desktop"; then
            run_as_user sed -i 's/^PrefersNonDefaultGPU=.*/PrefersNonDefaultGPU=false/' "$steam_desktop"
        elif grep -qE '^\[Desktop Entry\]' "$steam_desktop"; then
            run_as_user sed -i '0,/^\[Desktop Entry\]/a PrefersNonDefaultGPU=false' "$steam_desktop"
        else
            printf '\n[Desktop Entry]\nPrefersNonDefaultGPU=false\n' | run_as_user tee -a "$steam_desktop" >/dev/null
        fi
        steam_changed=1
    fi
    if [[ "$steam_changed" -eq 1 ]]; then
        local target_uid; target_uid="$(id -u "$TARGET_USER" 2>/dev/null || true)"
        if [[ -n "$target_uid" && -S "/run/user/${target_uid}/bus" ]]; then
            run_as_user env XDG_RUNTIME_DIR="/run/user/${target_uid}" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${target_uid}/bus" kbuildsycoca6 >/dev/null 2>&1 || true
        else
            run_as_user kbuildsycoca6 >/dev/null 2>&1 || true
        fi
    fi

    echo -e "\n${YELLOW}[3/5] Flathub и враппер nvgame...${NC}"
    run_as_user mkdir -p "$USER_HOME/.local/share/Steam" "$USER_HOME/.cache/nvidia/GLCache-nvgame"
    if command -v flatpak >/dev/null 2>&1; then
        sudo flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
    fi

    sudo tee /usr/local/bin/nvgame > /dev/null << 'EOF'
#!/usr/bin/env bash
if [[ $EUID -eq 0 ]]; then
    echo "nvgame: не запускайте от root (Steam/Proton не любят root-окружение)" >&2
    exit 1
fi

USE_PCORES=0
FPS_LIMIT=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        -p|--pcores)
            USE_PCORES=1
            shift
            ;;
        -f|--fps)
            if [[ $# -lt 2 || ! "$2" =~ ^[0-9]+$ ]]; then
                echo "nvgame: укажите число FPS после $1 (например: nvgame -p -f 90 %command%)" >&2
                exit 1
            fi
            FPS_LIMIT="$2"
            shift 2
            ;;
        -h|--help)
            echo "Использование в Steam: nvgame [-p] [-f FPS] %command%"
            echo "  -p, --pcores      Установить WINE_CPU_TOPOLOGY (8 P-ядер) без taskset"
            echo "  -f, --fps <число> Ограничить FPS через DXVK_CONFIG (например: 90 или 120)"
            exit 0
            ;;
        --)
            shift
            break
            ;;
        *)
            break
            ;;
    esac
done

if [[ $# -eq 0 ]]; then
    echo "Использование в Steam: nvgame [-p] [-f FPS] %command%" >&2
    echo "  -p, --pcores      Установить WINE_CPU_TOPOLOGY (8 P-ядер) без taskset" >&2
    echo "  -f, --fps <число> Ограничить FPS через DXVK_CONFIG (например: 90 или 120)" >&2
    exit 1
fi

export __NV_PRIME_RENDER_OFFLOAD=1
export __GLX_VENDOR_LIBRARY_NAME=nvidia
export __VK_LAYER_NV_optimus=NVIDIA_only
export __GL_SHADER_DISK_CACHE=1
export __GL_SHADER_DISK_CACHE_SIZE=10737418240
export __GL_SHADER_DISK_CACHE_SKIP_CLEANUP=1
export __GL_SHADER_DISK_CACHE_PATH="$HOME/.cache/nvidia/GLCache-nvgame"
export MESA_SHADER_CACHE_MAX_SIZE=10G
export DXVK_ENABLE_NVAPI=1
mkdir -p "$__GL_SHADER_DISK_CACHE_PATH" 2>/dev/null || true

if [[ -n "$FPS_LIMIT" ]]; then
    fps_rule="dxgi.maxFrameRate = ${FPS_LIMIT}; d3d9.maxFrameRate = ${FPS_LIMIT}"
    if [[ -n "${DXVK_CONFIG:-}" ]]; then
        export DXVK_CONFIG="${DXVK_CONFIG}; ${fps_rule}"
    else
        export DXVK_CONFIG="${fps_rule}"
    fi
fi

if [[ "$USE_PCORES" -eq 1 && -r /sys/devices/cpu_core/cpus ]]; then
    p_cpus="$(< /sys/devices/cpu_core/cpus)"
    if [[ -n "$p_cpus" ]]; then
        topo_arr=()
        IFS="," read -ra _parts <<< "$p_cpus"
        for _part in "${_parts[@]}"; do
            if [[ "$_part" =~ ^([0-9]+)-([0-9]+)$ ]]; then
                for (( _i=${BASH_REMATCH[1]}; _i<=${BASH_REMATCH[2]}; _i++ )); do
                    topo_arr+=("$_i")
                done
            elif [[ "$_part" =~ ^[0-9]+$ ]]; then
                topo_arr+=("$_part")
            fi
        done
        if [[ ${#topo_arr[@]} -gt 0 ]]; then
            IFS=","
            export WINE_CPU_TOPOLOGY="${#topo_arr[@]}:${topo_arr[*]}"
            unset IFS
        fi
    fi
fi

exec systemd-inhibit --what=idle:sleep:handle-lid-switch --who="nvgame" --why="Game is running" "$@"
EOF
    sudo chmod 0755 /usr/local/bin/nvgame
    if command -v restorecon >/dev/null 2>&1; then sudo restorecon -F /usr/local/bin/nvgame || true; fi

    echo -e "\n${YELLOW}[4/5] Starship, шрифт JetBrainsMono Nerd Font, Fish и Konsole...${NC}"
    if ! command -v starship >/dev/null 2>&1; then
        TMP_TAR="$(mktemp --suffix=.tar.gz)"
        curl -fL --progress-bar --connect-timeout 10 --max-time 180 --retry 2 --retry-delay 2 "https://github.com/starship/starship/releases/latest/download/starship-x86_64-unknown-linux-gnu.tar.gz" -o "$TMP_TAR"
        tar -tzf "$TMP_TAR" >/dev/null
        sudo tar -xzf "$TMP_TAR" -C /usr/local/bin starship
        sudo chmod 0755 /usr/local/bin/starship
        if command -v restorecon >/dev/null 2>&1; then sudo restorecon -F /usr/local/bin/starship || true; fi
        rm -f "$TMP_TAR"; TMP_TAR=""
    fi

    local font_dir="$USER_HOME/.local/share/fonts/JetBrainsMonoNerd"
    run_as_user mkdir -p "$font_dir"
    if ! run_as_user fc-list : family 2>/dev/null | grep -i "JetBrainsMono Nerd Font" >/dev/null; then
        TMP_ZIP="$(mktemp --suffix=.zip)"
        curl -fL --progress-bar --connect-timeout 10 --max-time 180 --retry 2 --retry-delay 2 "https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.zip" -o "$TMP_ZIP"
        unzip -t "$TMP_ZIP" >/dev/null
        chmod 0644 "$TMP_ZIP"
        run_as_user unzip -qo -j "$TMP_ZIP" "*.ttf" "*.otf" -d "$font_dir" 2>/dev/null || run_as_user unzip -qo -j "$TMP_ZIP" "*.ttf" -d "$font_dir" 2>/dev/null || true
        rm -f "$TMP_ZIP"; TMP_ZIP=""
        run_as_user fc-cache -fv >/dev/null 2>&1 || true
    fi

    run_as_user mkdir -p "$USER_HOME/.config/fish" "$USER_HOME/.local/share/konsole"
    backup_user_file "$USER_HOME/.config/starship.toml"
    run_as_user tee "$USER_HOME/.config/starship.toml" > /dev/null << 'EOF'
add_newline = false
[character]
success_symbol = "[·❯❯](bold green)"
error_symbol = "[✗](bold red)[❯](bold yellow)[❯](bold green)"
[cmd_duration]
disabled = true
[directory]
read_only = " 🔒"
read_only_style = "cyan"
[git_branch]
symbol = "[ ](bold green)"
truncation_length = 6
truncation_symbol = ""
EOF

    backup_user_file "$USER_HOME/.config/fish/config.fish"
    run_as_user tee "$USER_HOME/.config/fish/config.fish" > /dev/null << 'EOF'
set -g -x fish_greeting ''
alias clean='sudo dnf autoremove -y && sudo dnf clean all'
alias gpuinfo='nvidia-smi'

function upd --description "Update DNF5 and Flatpak"
    sudo dnf upgrade -y --refresh; or return $status
    if command -q flatpak
        flatpak update -y
    end
end

function rtd3 --description "Check NVIDIA GPU runtime PM status"
    for d in /sys/bus/pci/devices/*
        set -l vendor (cat "$d/vendor" 2>/dev/null)
        if test "$vendor" = "0x10de"
            if grep -qE '^0x030(000|200)$' "$d/class" 2>/dev/null
                set -l state (cat "$d/power/runtime_status" 2>/dev/null)
                echo "NVIDIA ("(basename "$d")"): $state"
            end
        end
    end
end

if status is-interactive; and command -q starship
    starship init fish | source
    if not functions -q _starship_fish_prompt
        functions -c fish_prompt _starship_fish_prompt
    end
    function fish_prompt
        if set -q CMD_DURATION; and test $CMD_DURATION -gt 2000
            set -l total_s (math "floor($CMD_DURATION / 1000)")
            set -l m (math "floor($total_s / 60)")
            set -l s (math "$total_s % 60")
            if test $m -gt 0
                echo -n (set_color --bold yellow)"[время: "$m"м "$s"с] "(set_color normal)
            else
                set -l s_dec (math -s1 "$CMD_DURATION / 1000")
                echo -n (set_color --bold yellow)"[время: "$s_dec"с] "(set_color normal)
            end
        end
        _starship_fish_prompt
    end
end
EOF

    backup_user_file "$USER_HOME/.local/share/konsole/Newbl1nk.colorscheme"
    run_as_user tee "$USER_HOME/.local/share/konsole/Newbl1nk.colorscheme" > /dev/null << 'EOF'
[Background]
Color=27,35,44
[BackgroundFaint]
Color=18,18,18
[BackgroundIntense]
Color=18,18,18
[Color0]
Color=27,29,30
[Color0Faint]
Color=27,29,30
[Color0Intense]
Color=80,83,84
[Color1]
Color=249,38,114
[Color1Faint]
Color=249,38,114
[Color1Intense]
Color=255,0,0
[Color2]
Color=130,180,20
[Color2Faint]
Color=130,180,20
[Color2Intense]
Color=125,214,66
[Color3]
Color=253,151,31
[Color3Faint]
Color=253,151,31
[Color3Intense]
Color=254,237,108
[Color4]
Color=78,130,170
[Color4Faint]
Color=78,130,170
[Color4Intense]
Color=12,115,194
[Color5]
Color=140,84,254
[Color5Faint]
Color=140,84,254
[Color5Intense]
Color=158,111,254
[Color6]
Color=108,130,134
[Color6Faint]
Color=70,84,87
[Color6Intense]
Color=137,156,161
[Color7]
Color=204,204,198
[Color7Faint]
Color=204,204,198
[Color7Intense]
Color=248,248,242
[Foreground]
Color=204,204,198
[ForegroundFaint]
Color=160,160,160
[ForegroundIntense]
Color=255,255,255
[General]
Blur=false
ColorRandomization=false
Description=New bl1nk
Opacity=1
EOF

    backup_user_file "$USER_HOME/.local/share/konsole/Fish.profile"
    run_as_user tee "$USER_HOME/.local/share/konsole/Fish.profile" > /dev/null << 'EOF'
[Appearance]
ColorScheme=Newbl1nk
Font=JetBrainsMono Nerd Font,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1
[General]
Command=/usr/bin/fish
Name=Fish
Parent=FALLBACK/
EOF

    if command -v kwriteconfig6 >/dev/null 2>&1; then
        run_as_user kwriteconfig6 --file "$USER_HOME/.config/konsolerc" --group "Desktop Entry" --key "DefaultProfile" "Fish.profile" || true
    fi

    backup_user_file "$USER_HOME/.nanorc"
    run_as_user tee "$USER_HOME/.nanorc" > /dev/null << 'EOF'
set historylog
set linenumbers
set titlecolor bold,lightwhite,blue
set statuscolor bold,green
set errorcolor bold,lightwhite,red
set stripecolor ,yellow
set numbercolor bold,cyan
set keycolor bold,green
bind ^S savefile main
include "/usr/share/nano/*.nanorc"
EOF
    backup_root_file /root/.nanorc
    sudo install -m 0644 -o root -g root "$USER_HOME/.nanorc" /root/.nanorc

    echo -e "\n${YELLOW}[5/5] Назначение Fish оболочкой по умолчанию...${NC}"
    if [[ -x "/usr/bin/fish" ]]; then
        grep -qx "/usr/bin/fish" /etc/shells 2>/dev/null || echo "/usr/bin/fish" | sudo tee -a /etc/shells > /dev/null
        sudo usermod -s "/usr/bin/fish" "$TARGET_USER"
    fi

    local ffmpeg_ver
    ffmpeg_ver="$(ffmpeg -version 2>/dev/null | awk 'NR==1{print $3}' | sed 's/^n//' || echo 'установлен')"

    echo -e "\n${GREEN}✔ Этап 2 успешно завершён за $(format_duration $(( SECONDS - start_ts ))).${NC}"
    echo -e "${CYAN}  Сводка Этапа 2:${NC}"
    echo -e "    • Кодеки и игры  : ffmpeg ${ffmpeg_ver} | в Steam: nvgame %command%"
    echo -e "    • Дополнительно  : Превью Dolphin: готовы | Оболочка: Fish + Starship + Konsole (Newbl1nk) | команда rtd3"
}

step_3_damx() {
    echo -e "${DIM}${H_LINE}${NC}"
    echo -e "${CYAN}  ЭТАП 3: DIV ACER MANAGER MAX (DAMX) (ACER NITRO V15-51)             ${NC}"
    echo -e "${DIM}${H_LINE}${NC}"
    check_secure_boot

    local running_kver latest_kver
    running_kver="$(uname -r)"
    latest_kver="$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-core 2>/dev/null | sort -V | tail -n 1 || true)"
    if [[ -n "$latest_kver" && "$latest_kver" != "$running_kver" ]]; then
        echo -e "${RED}Ошибка: загружено старое ядро (${running_kver}), но установлено новое (${latest_kver}).${NC}" >&2
        echo -e "${YELLOW}Перезагрузите ноутбук и запустите Этап 3 снова.${NC}" >&2
        return 1
    fi

    wait_for_dnf_lock
    init_sudo_keepalive
    local start_ts=$SECONDS
    WORK_BASE="$(mktemp -d /tmp/damx_build.XXXXXX)"
    local work_damx="${WORK_BASE}/damx"
    local docs_dir="$USER_HOME/Документы"
    [[ -d "$docs_dir" ]] || [[ ! -d "$USER_HOME/Documents" ]] || docs_dir="$USER_HOME/Documents"
    local archive_store="${docs_dir}/damx-archives"

    echo -e "\n${YELLOW}[1/3] Зависимости сборки linuwu_sense (${running_kver})...${NC}"
    if rpm -q "kernel-devel-${running_kver}" >/dev/null 2>&1 || [[ -n "$(dnf repoquery -q "kernel-devel-${running_kver}" 2>/dev/null || true)" ]]; then
        sudo dnf install -y "kernel-devel-${running_kver}" kernel-headers gcc make tar xz
    else
        sudo dnf install -y kernel-devel kernel-headers gcc make tar xz
    fi

    echo -e "\n${YELLOW}[2/3] Поиск или загрузка архива DAMX...${NC}"
    local local_archive
    local_archive="$(find "$USER_HOME" -maxdepth 4 -name "DAMX-*.tar.xz" ! -path "*/damx-archives/*" 2>/dev/null | sort -V | tail -n 1 || true)"

    if [[ -z "$local_archive" || ! -f "$local_archive" ]]; then
        echo -e "${CYAN}Загрузка релиза DAMX с GitHub...${NC}"
        local api_json download_url=""
        api_json="$(curl -fsSL --connect-timeout 10 -H "Accept: application/vnd.github+json" "https://api.github.com/repos/PXDiv/Div-Acer-Manager-Max/releases/latest" 2>/dev/null || true)"
        if [[ -n "$api_json" ]]; then
            download_url="$(python3 -c 'import json, sys; d=json.load(sys.stdin); print(next((a["browser_download_url"] for a in d.get("assets",[]) if a["name"].startswith("DAMX-") and a["name"].endswith(".tar.xz")), ""))' <<< "$api_json" 2>/dev/null || true)"
        fi
        if [[ -n "$download_url" ]]; then
            local cand_file="${docs_dir}/$(basename "$download_url")"
            run_as_user mkdir -p "$docs_dir"
            if run_as_user curl -fL --progress-bar --connect-timeout 10 --max-time 180 --retry 2 --retry-delay 2 "$download_url" -o "$cand_file" && tar -tJf "$cand_file" >/dev/null 2>&1; then
                local_archive="$cand_file"
            else
                rm -f "$cand_file"
            fi
        fi
    fi

    if [[ -z "$local_archive" || ! -f "$local_archive" ]]; then
        local_archive="$(find "$archive_store" -maxdepth 2 -name "DAMX-*.tar.xz" 2>/dev/null | sort -V | tail -n 1 || true)"
    fi

    local archive_ok=0
    if [[ -n "$local_archive" && -f "$local_archive" ]]; then
        (tar -tJf "$local_archive" >/dev/null 2>&1 || sudo tar -tJf "$local_archive" >/dev/null 2>&1) && archive_ok=1
    fi
    if [[ $archive_ok -eq 0 ]]; then
        echo -e "${RED}Архив DAMX-*.tar.xz не найден или повреждён!${NC}" >&2
        echo -e "${YELLOW}Скачайте архив вручную на GitHub: PXDiv / Div-Acer-Manager-Max -> Releases${NC}" >&2
        echo -e "${YELLOW}и положите его в ${docs_dir}, после чего запустите Этап 3 снова.${NC}" >&2
        return 1
    fi

    echo -e "\n${YELLOW}[3/3] Распаковка, сборка и регистрация автопересборки...${NC}"
    mkdir -p "$work_damx"
    tar -xJf "$local_archive" -C "$work_damx" 2>/dev/null || {
        sudo tar -xJf "$local_archive" -C "$work_damx"
        sudo chown -R "$TARGET_USER:$(id -gn "$TARGET_USER")" "$work_damx"
    }

    if command -v dkms >/dev/null 2>&1; then
        while IFS= read -r dkms_entry; do
            [[ -n "$dkms_entry" ]] && sudo dkms remove "$dkms_entry" --all 2>/dev/null || true
        done < <(dkms status 2>/dev/null | awk -F'[,:]' '/linuwu[-_]sense/ {gsub(/^[[:space:]]+|[[:space:]]+$/, "", $1); gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); if ($1 != "" && $2 != "") printf "%s/%s\n", $1, $2}' | sort -u)
    fi

    local src_file linuwu_src_dir=""
    src_file="$(find "$work_damx" -iname "linuwu*sense.c" | head -n 1 || true)"
    if [[ -n "$src_file" ]]; then
        local d; d="$(dirname "$src_file")"
        while [[ "$d" != "/" && "$d" != "$work_damx" ]]; do
            [[ -f "$d/Makefile" ]] && { linuwu_src_dir="$d"; break; }
            d="$(dirname "$d")"
        done
    fi

    if [[ -n "$linuwu_src_dir" ]]; then
        local probe_dir="${WORK_BASE}/probe"
        local probe_log="${WORK_BASE}/linuwu-probe.log"
        rm -rf "$probe_dir"
        cp -r "$linuwu_src_dir" "$probe_dir"
        if ( cd "$probe_dir" && make KVER="$running_kver" KERNELRELEASE="$running_kver" clean all ) >"$probe_log" 2>&1; then
            echo -e "${GREEN}Пробная сборка linuwu_sense прошла без правок исходников.${NC}"
        elif grep -rqE '\bstrncpy\(' "$linuwu_src_dir" --include='*.c' --include='*.h' 2>/dev/null && \
             grep -qE '\bstrscpy\(' "/lib/modules/${running_kver}/build/include/linux/string.h" \
                 "/lib/modules/${running_kver}/build/include/linux/fortify-string.h" 2>/dev/null; then
            echo -e "${YELLOW}[!] Пробная сборка не удалась — применяем патч strncpy -> strscpy. Изменяемые места:${NC}"
            grep -rnE '\bstrncpy\(' "$linuwu_src_dir" --include='*.c' --include='*.h' 2>/dev/null || true
            find "$linuwu_src_dir" \( -name "*.c" -o -name "*.h" \) -exec sed -i -E 's/\bstrncpy\(/strscpy(/g' {} +
        else
            echo -e "${YELLOW}[!] Пробная сборка linuwu_sense не удалась, и причина не в strncpy. Хвост лога:${NC}"
            tail -n 15 "$probe_log" 2>/dev/null || true
        fi
        rm -rf "$probe_dir"
    fi

    local damx_root search_root install_script
    damx_root="$(find "$work_damx" -mindepth 1 -maxdepth 2 -type d \( -iname "*damx*" -o -iname "*acer*manager*" \) | head -n 1 || true)"
    search_root="${damx_root:-$work_damx}"
    echo -e "${CYAN}[i] Корень установщика DAMX: ${search_root}${NC}"

    install_script="$(find "$search_root" -maxdepth 3 -type f -name "setup.sh" | head -n 1 || true)"
    if [[ -z "$install_script" ]]; then
        install_script="$(find "$search_root" -maxdepth 3 -type f -name "install.sh" | head -n 1 || true)"
    fi

    if [[ -z "$install_script" ]]; then
        echo -e "${RED}Не найден внутренний скрипт setup.sh/install.sh внутри архива DAMX.${NC}" >&2
        return 1
    fi

    sudo modprobe -r linuwu_sense 2>/dev/null || true
    chmod +x "$install_script"
    ( cd "$(dirname "$install_script")" && sudo env HOME="$USER_HOME" ./"$(basename "$install_script")" </dev/tty )
    local damx_user_dir
    for damx_user_dir in "$USER_HOME/.config/DAMX" "$USER_HOME/.local/share/DAMX" "$USER_HOME/.config/Div-Acer-Manager-Max" "$USER_HOME/.local/share/Div-Acer-Manager-Max"; do
        if [[ -e "$damx_user_dir" ]]; then
            sudo chown -R "$TARGET_USER:$(id -gn "$TARGET_USER")" "$damx_user_dir" 2>/dev/null || true
        fi
    done

    if command -v restorecon >/dev/null 2>&1; then
        sudo restorecon -RF /usr/bin/DAMX /usr/local/bin/DAMX /usr/lib/systemd/system/damx* /etc/systemd/system/damx* 2>/dev/null || true
    fi

    if [[ -n "$linuwu_src_dir" ]]; then
        sudo modprobe -r linuwu_sense 2>/dev/null || true
        sudo rm -rf /usr/src/linuwu-sense
        sudo cp -r "$linuwu_src_dir" /usr/src/linuwu-sense
        sudo mkdir -p /usr/local/libexec

        sudo tee /usr/local/libexec/linuwu-sense-rebuild.sh > /dev/null << 'EOF'
#!/usr/bin/env bash
set -euo pipefail
KVER="$(uname -r)"
SRC_DIR="/usr/src/linuwu-sense"
[[ -d "$SRC_DIR" && -f "$SRC_DIR/Makefile" && -d "/lib/modules/${KVER}/build" ]] || exit 0
if ! modinfo -k "$KVER" -n linuwu_sense >/dev/null 2>&1; then
    make -C "$SRC_DIR" KVER="$KVER" KERNELRELEASE="$KVER" clean all
    make -C "$SRC_DIR" KVER="$KVER" KERNELRELEASE="$KVER" install
    depmod -a "$KVER"
    MOD_PATH="$(modinfo -k "$KVER" -n linuwu_sense 2>/dev/null || true)"
    if [[ -n "$MOD_PATH" ]] && command -v restorecon >/dev/null 2>&1; then
        restorecon -F "$(readlink -f "$MOD_PATH")" 2>/dev/null || true
    fi
fi
modprobe linuwu_sense 2>/dev/null || true
EOF
        sudo chmod +x /usr/local/libexec/linuwu-sense-rebuild.sh
        if command -v restorecon >/dev/null 2>&1; then
            sudo restorecon -RF /usr/src/linuwu-sense /usr/local/libexec/linuwu-sense-rebuild.sh || true
        fi

        sudo tee /etc/systemd/system/linuwu-sense-rebuild.service > /dev/null << 'EOF'
[Unit]
Description=Rebuild and load linuwu_sense kernel module for new kernel
After=local-fs.target
Before=damx-daemon.service
ConditionPathExists=/usr/src/linuwu-sense/Makefile
[Service]
Type=oneshot
ExecStart=/usr/local/libexec/linuwu-sense-rebuild.sh
TimeoutStartSec=120
[Install]
WantedBy=multi-user.target
EOF
        sudo mkdir -p /etc/systemd/system/damx-daemon.service.d
        echo -e "[Unit]\nWants=linuwu-sense-rebuild.service\nAfter=linuwu-sense-rebuild.service" | sudo tee /etc/systemd/system/damx-daemon.service.d/wait-module.conf > /dev/null
        sudo systemctl daemon-reload
        sudo systemctl enable linuwu-sense-rebuild.service
        sudo systemctl enable damx-daemon.service 2>/dev/null || true
        sudo depmod -a "$running_kver" 2>/dev/null || true
        local init_mod_path
        init_mod_path="$(modinfo -k "$running_kver" -n linuwu_sense 2>/dev/null || true)"
        if [[ -n "$init_mod_path" ]] && command -v restorecon >/dev/null 2>&1; then
            sudo restorecon -F "$(readlink -f "$init_mod_path")" 2>/dev/null || true
        fi
        sudo modprobe linuwu_sense 2>/dev/null || true
    fi

    run_as_user mkdir -p "$archive_store"
    local dest_archive="${archive_store}/$(basename "$local_archive")"
    if [[ "$local_archive" != "$dest_archive" ]]; then
        mv -f "$local_archive" "$dest_archive" 2>/dev/null || run_as_user mv -f "$local_archive" "$dest_archive" 2>/dev/null || sudo mv -f "$local_archive" "$dest_archive"
        sudo chown "$TARGET_USER:$(id -gn "$TARGET_USER")" "$dest_archive" 2>/dev/null || true
    fi

    rm -rf "$WORK_BASE"; WORK_BASE=""

    local sense_state="не загружен (активируется после перезагрузки)"
    if lsmod 2>/dev/null | grep "^linuwu_sense[[:space:]]" >/dev/null; then
        sense_state="загружен в ядро"
    fi
    local rebuild_state="отключён"
    if systemctl is-enabled --quiet linuwu-sense-rebuild.service 2>/dev/null; then
        rebuild_state="включён"
    fi

    echo -e "\n${GREEN}✔ Этап 3 (DAMX) успешно завершён за $(format_duration $(( SECONDS - start_ts ))).${NC}"
    echo -e "${CYAN}  Сводка Этапа 3:${NC}"
    echo -e "    • Модуль ядра    : linuwu_sense (${sense_state}) | автопересборка: ${rebuild_state}"
    echo -e "    • Архив DAMX     : ${dest_archive}"
    echo -e "    • Клавиша Nitro  : назначьте команду /usr/bin/DAMX в Параметрах KDE -> Клавиатура"
}

run_verify() {
    local v_path="" candidate
    for candidate in \
        "${SCRIPT_DIR}/verify.sh" \
        "${USER_HOME}/Документы/Fedora/verify.sh" \
        "${USER_HOME}/Documents/Fedora/verify.sh" \
        "${USER_HOME}/Fedora/verify.sh"; do
        if [[ -f "$candidate" ]]; then
            v_path="$candidate"
            break
        fi
    done

    # || true: ненулевой код verify.sh (при наличии FAIL) не должен прерывать работу главного меню
    if [[ -n "$v_path" ]]; then
        bash "$v_path" || true
    else
        echo -e "${CYAN}[i] Локальный verify.sh не найден. Загрузка с GitHub...${NC}"
        local tmp_v; tmp_v="$(mktemp /tmp/verify.XXXXXX.sh)"
        if curl -fsSL --connect-timeout 10 --max-time 30 --retry 2 --retry-delay 2 "https://raw.githubusercontent.com/Slemen/Fedora/main/verify.sh?t=$(date +%s)" -o "$tmp_v"; then
            bash "$tmp_v" || true
        else
            echo -e "${RED}Ошибка: не удалось загрузить verify.sh с GitHub!${NC}" >&2
        fi
        rm -f "$tmp_v"
    fi
}

# --- 5. ДИСПЕТЧЕР ИЗОЛИРОВАННОГО ЗАПУСКА (СОХРАНЯЕТ set -e) ---

case "${1:-}" in
    --step1)   step_1_base_and_nvidia; notify_reboot_required "Этап 1 завершён. Перезагрузите ноутбук для загрузки нового ядра и драйвера NVIDIA."; exit 0 ;;
    --step2)   step_2_software_and_env; notify_reboot_required "Этап 2 завершён. Перезагрузите ноутбук для применения Fish и окружения."; exit 0 ;;
    --step3)           step_3_damx; notify_reboot_required "Этап 3 завершён. Перезагрузите ноутбук для активации модуля linuwu_sense и DAMX."; exit 0 ;;
    --btrfs-assistant) check_network; wait_for_dnf_lock; init_sudo_keepalive; install_btrfs_assistant; exit 0 ;;
esac

# --- 6. ГЛАВНОЕ МЕНЮ ---

pad_col() {
    local text="$1" width="$2"
    local plain pad
    plain="$(printf '%b' "$text" | sed -E 's/\x1b\[[0-9;]*m//g')"
    pad=$(( width - ${#plain} ))
    [[ $pad -lt 0 ]] && pad=0
    printf '%b%*s' "$text" "$pad" ""
}

lr_row() {
    local left="$1" right="$2" width=74
    local lp rp gap
    lp="$(printf '%b' "$left" | sed -E 's/\x1b\[[0-9;]*m//g')"
    rp="$(printf '%b' "$right" | sed -E 's/\x1b\[[0-9;]*m//g')"
    gap=$(( width - ${#lp} - ${#rp} ))
    [[ $gap -lt 1 ]] && gap=1
    printf "  %b%*s%b\n" "$left" "$gap" "" "$right"
}

while true; do
    clear
    running_kver="$(uname -r)"
    latest_kver="$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-core 2>/dev/null | sort -V | tail -n 1 || true)"
    latest_kver="${latest_kver:-$running_kver}"
    fedora_rel="$(rpm -E %fedora 2>/dev/null || echo '?')"
    free_root="$(df -P -h / 2>/dev/null | awk 'NR==2 {print $4}' || echo 'н/д')"
    power_info="$(get_power_info)"
    snap_info="$(get_snapper_info)"

    nv_drv_ver=""
    [[ -r /sys/module/nvidia/version ]] && nv_drv_ver="$(awk '{print $1}' /sys/module/nvidia/version 2>/dev/null || true)"
    nv_drv_short="${nv_drv_ver%.*}"
    gpu_pm=""
    for _d in /sys/bus/pci/devices/*; do
        if [[ -f "$_d/vendor" && "$(cat "$_d/vendor" 2>/dev/null)" == "0x10de" ]] && \
           [[ -f "$_d/class" ]] && grep -qE '^0x030(000|200)$' "$_d/class" 2>/dev/null; then
            gpu_pm="$(cat "$_d/power/runtime_status" 2>/dev/null || true)"
            break
        fi
    done

    s1_ok=0
    rpm -q akmod-nvidia >/dev/null 2>&1 && [[ -f /etc/sysctl.d/99-nitro-tweaks.conf ]] && [[ -f /etc/snapper/configs/root ]] && s1_ok=1
    S1="[ ]"; gpu_val="${RED}нет${NC}"
    if [[ $s1_ok -eq 1 ]]; then
        if (lsmod 2>/dev/null | grep -E '^nvidia(_drm|_modeset)?[[:space:]]' >/dev/null || (command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi -L >/dev/null 2>&1)) && [[ "$running_kver" == "$latest_kver" ]]; then
            S1="${GREEN}[✓]${NC}"
            ver_note=""
            [[ -n "$nv_drv_short" ]] && ver_note=" ${DIM}· ${nv_drv_short}${NC}"
            pm_note=""
            if [[ "$gpu_pm" == "suspended" ]]; then
                pm_note=" ${DIM}(спит)${NC}"
            elif [[ "$gpu_pm" == "active" ]]; then
                pm_note=" ${DIM}(активна)${NC}"
            fi
            gpu_val="${GREEN}RTX 3050${NC}${ver_note}${pm_note}"
        else
            S1="${YELLOW}[↻]${NC}"
            gpu_val="${YELLOW}RTX 3050 · ждёт ребут${NC}"
        fi
    fi

    s2_ok=0
    if [[ -x /usr/local/bin/nvgame ]] && \
       [[ -f "$USER_HOME/.config/fish/config.fish" ]] && \
       [[ -f "$USER_HOME/.config/starship.toml" ]]; then
        s2_ok=1
        for b in fish steam; do
            command -v "$b" >/dev/null 2>&1 || { s2_ok=0; break; }
        done
    fi
    S2="[ ]"
    if [[ $s2_ok -eq 1 ]]; then
        [[ "$(getent passwd "$TARGET_USER" 2>/dev/null | cut -d: -f7)" == "/usr/bin/fish" ]] && S2="${GREEN}[✓]${NC}" || S2="${YELLOW}[↻]${NC}"
    fi

    s3_ok=0
    (command -v DAMX >/dev/null 2>&1 || [[ -x /usr/bin/DAMX ]]) && [[ -d /usr/src/linuwu-sense ]] && s3_ok=1
    S3="[ ]"; damx_val="${RED}нет${NC}"
    if [[ $s3_ok -eq 1 ]]; then
        if lsmod 2>/dev/null | grep "^linuwu_sense[[:space:]]" >/dev/null; then
            S3="${GREEN}[✓]${NC}"; damx_val="${GREEN}активен${NC}"
        else
            S3="${YELLOW}[↻]${NC}"; damx_val="${YELLOW}ждёт ребут${NC}"
        fi
    fi

    S4="[ ]"; verify_note=""
    if [[ -f "$USER_HOME/.cache/fedora_verify_last.status" ]]; then
        v_raw="$(head -n 1 "$USER_HOME/.cache/fedora_verify_last.status" 2>/dev/null | tr -d '[:space:]')"
        v_score="${v_raw%%|*}"
        v_kver=""
        [[ "$v_raw" == *"|"* ]] && v_kver="${v_raw#*|}"
        if [[ "$v_score" =~ ^([0-9]+)/([0-9]+)$ ]]; then
            if [[ -n "$v_kver" && "$v_kver" != "$running_kver" ]]; then
                S4="${YELLOW}[!]${NC}"; verify_note="          ${YELLOW}${v_score}, другое ядро${NC}"
            elif [[ "${BASH_REMATCH[1]}" -eq "${BASH_REMATCH[2]}" ]]; then
                S4="${GREEN}[✓]${NC}"; verify_note="          ${GREEN}${v_score} OK${NC}"
            else
                S4="${YELLOW}[!]${NC}"; verify_note="          ${YELLOW}${v_score}${NC}"
            fi
        fi
    fi

    done_count=0
    [[ "$S1" == *"✓"* ]] && ((++done_count))
    [[ "$S2" == *"✓"* ]] && ((++done_count))
    [[ "$S3" == *"✓"* ]] && ((++done_count))
    [[ "$S4" == *"✓"* ]] && ((++done_count))

    prog_bar=""
    for ((i=1; i<=4; i++)); do
        if [[ $i -le $done_count ]]; then prog_bar+="${GREEN}■${NC}"; else prog_bar+="${DIM}□${NC}"; fi
    done

    if [[ "$done_count" -eq 4 ]]; then
        sys_badge="${GREEN}Система готова${NC}"
    elif [[ "$running_kver" != "$latest_kver" || "$S1" == *"↻"* || "$S3" == *"↻"* ]]; then
        sys_badge="${YELLOW}Нужна перезагрузка${NC}"
    elif [[ "$S4" == *"!"* ]]; then
        sys_badge="${YELLOW}Есть замечания${NC}"
    else
        sys_badge="${DIM}В процессе настройки${NC}"
    fi

    kver_clean="${running_kver%.x86_64}"
    if [[ "$running_kver" == "$latest_kver" ]]; then
        kernel_val="${GREEN}${kver_clean}${NC} ${DIM}(OK)${NC}"
    else
        kernel_val="${YELLOW}${kver_clean} (ждёт ребут)${NC}"
    fi

    if [[ ! -f /etc/snapper/configs/root ]]; then
        snap_val="${RED}нет${NC}"
    elif [[ "$snap_info" == *"нет"* ]]; then
        snap_val="${YELLOW}0 снимков${NC}"
    elif [[ "$snap_info" == *"активен"* ]]; then
        snap_val="${GREEN}готов${NC} ${DIM}(Btrfs)${NC}"
    else
        snap_val="${snap_info} ${DIM}(Btrfs)${NC}"
    fi

    if [[ "$power_info" == *"СЕТЬ ("* ]]; then
        bat_part="${power_info#*СЕТЬ (}"
        bat_part="${bat_part%)*}"
        power_val="${GREEN}СЕТЬ${NC} ${DIM}· ${bat_part}${NC}"
    elif [[ "$power_info" == *"АКБ ("* ]]; then
        power_val="${power_info/ (/ · }"
        power_val="${power_val/)/}"
    else
        power_val="$power_info"
    fi

    lr_row "${GREEN}ACER NITRO V15-51${NC}" "${CYAN}FEDORA ${fedora_rel} KDE${NC}"
    echo -e "  ${DIM}${H_LINE}${NC}"
    printf "  %s  %s\n" "$(pad_col "${DIM}Ядро   ${NC} ${kernel_val}" 37)" "$(pad_col "${DIM}GPU    ${NC} ${gpu_val}" 35)"
    printf "  %s  %s\n" "$(pad_col "${DIM}Диск   ${NC} ${GREEN}${free_root}${NC} ${DIM}свободно${NC}" 37)" "$(pad_col "${DIM}DAMX   ${NC} ${damx_val}" 35)"
    printf "  %s  %s\n" "$(pad_col "${DIM}Snapper${NC} ${snap_val}" 37)" "$(pad_col "${DIM}Питание${NC} ${power_val}" 35)"
    echo -e "  ${DIM}${H_LINE}${NC}"
    lr_row "${DIM}Прогресс${NC}  ${prog_bar}  ${GREEN}${done_count}${NC}${DIM}/4${NC}" "$sys_badge"
    echo -e ""
    echo -e "  ${GREEN}1)${NC} ${S1} Базовая система   ${DIM}RPM Fusion · Snapper · NVIDIA · sysctl${NC}"
    echo -e "  ${GREEN}2)${NC} ${S2} Игровой стек      ${DIM}Кодеки · Steam · nvgame${NC}"
    echo -e "  ${GREEN}3)${NC} ${S3} Acer DAMX         ${DIM}Кулеры · профили питания · лимит батареи${NC}"
    echo -e "  ${CYAN}4)${NC} ${S4} Диагностика       ${DIM}Проверка всех 16 узлов${NC}${verify_note}"
    echo -e ""
    echo -e "  ${YELLOW}5)${NC}     Перезагрузка      ${DIM}Мягкий ребут через KDE${NC}"
    echo -e "  ${RED}0)${NC}     Выход"
    echo -e ""
    echo -e "  ${GREEN}[✓]${NC} ${DIM}готово${NC}  ${YELLOW}[!]${NC} ${DIM}замечания${NC}  ${YELLOW}[↻]${NC} ${DIM}нужен ребут${NC}  ${DIM}[ ] не выполнено${NC}"
    echo -e "  ${DIM}nvgame [-p] [-f 90] %command% · rtd3 · upd${NC}"
    echo -e ""
    read -rp "  Выберите действие [0-5]: " choice </dev/tty || exit 0
    choice="${choice//[[:space:]]/}"

    rc=0
    case "$choice" in
        1) bash "$SELF_SCRIPT" --step1   || rc=$? ;;
        2) bash "$SELF_SCRIPT" --step2   || rc=$? ;;
        3) bash "$SELF_SCRIPT" --step3   || rc=$? ;;
        4)
            run_verify
            read -rp "Нажмите Enter для возврата в меню..." </dev/tty
            continue
            ;;
        5) sudo -v </dev/tty 2>/dev/null || true; graceful_reboot ;;
        0) exit 0 ;;
        *) sleep 1; continue ;;
    esac

    if [[ $rc -ne 0 ]]; then
        read -rp "Этап завершился с ошибкой (код ${rc}). Нажмите Enter для возврата..." </dev/tty
    fi
done