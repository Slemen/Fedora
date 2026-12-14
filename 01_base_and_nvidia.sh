#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# ЭТАП 1: БАЗОВАЯ НАСТРОЙКА, RPM FUSION, BTRFS ASSISTANT, NVIDIA, SYSCTL, WI-FI
# ВНИМАНИЕ: Скрипт создан автором под собственные нужды и конкретное железо
# (Acer Nitro V15-51). Автор не несёт ответственности за последствия его использования.
# ==============================================================================

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
RED='\033[0;31m'
NC='\033[0m'

STEP="подготовка"
FINISHED=0
START_TS=$SECONDS
SUDO_PID=""
PARENT_PID=$$

format_duration() {
    local total=$1
    local m=$(( total / 60 ))
    local s=$(( total % 60 ))
    if [[ $m -gt 0 ]]; then
        printf '%dм %dс' "$m" "$s"
    else
        printf '%dс' "$s"
    fi
}

on_exit() {
    local rc=$?
    if [[ -n "$SUDO_PID" ]]; then
        kill "$SUDO_PID" 2>/dev/null || true
    fi
    if [[ $FINISHED -eq 0 && $rc -ne 0 ]]; then
        echo -e "\n${RED}[ОШИБКА] Скрипт остановлен на шаге: ${STEP}. Исправьте причину выше и запустите снова.${NC}" >&2
    fi
}
trap on_exit EXIT

resolve_target_user() {
    local candidate="${SUDO_USER:-$USER}"
    if [[ "$candidate" == "root" ]]; then
        local login_user
        login_user="$(logname 2>/dev/null || true)"
        if [[ -n "$login_user" && "$login_user" != "root" ]]; then
            candidate="$login_user"
        fi
    fi
    printf '%s' "$candidate"
}

TARGET_USER="$(resolve_target_user)"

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

# Проверка наличия подключённых RPM Fusion.
# По умолчанию проверяет только ВКЛЮЧЁННЫЕ репозитории (--enabled),
# чтобы не считать «подключённым» отключённый репозиторий.
# Передайте "all" первым аргументом, если нужно учитывать и отключённые.
has_rpmfusion_repo() {
    local mode="${1:-enabled}"
    local repo_file

    if [[ "$mode" == "all" ]]; then
        for repo_file in /etc/yum.repos.d/rpmfusion-*.repo /usr/share/dnf5/repos.d/rpmfusion-*.repo; do
            [[ -f "$repo_file" ]] && return 0
        done
        dnf repolist --all 2>/dev/null | grep -qiE 'rpmfusion-(free|nonfree)'
    else
        if dnf repolist --enabled 2>/dev/null | grep -qiE 'rpmfusion-(free|nonfree)'; then
            return 0
        fi
        for repo_file in /etc/yum.repos.d/rpmfusion-*.repo /usr/share/dnf5/repos.d/rpmfusion-*.repo; do
            if [[ -f "$repo_file" ]] && grep -qE '^[[:space:]]*enabled[[:space:]]*=[[:space:]]*1([[:space:]]|$)' "$repo_file" 2>/dev/null; then
                return 0
            fi
        done
        return 1
    fi
}

repeat_char() {
    local ch="$1"
    local count="$2"
    local out=""
    local i=0
    while [[ $i -lt $count ]]; do
        out+="$ch"
        ((++i))
    done
    printf '%s' "$out"
}

has_nvidia_ko_for_kver() {
    local kver="$1"
    local mod_dir="/lib/modules/${kver}"
    [[ -d "$mod_dir" ]] || return 1

    local search_roots=()
    for sub in "extra" "updates" "weak-updates" "kernel/drivers/video"; do
        [[ -d "${mod_dir}/${sub}" ]] && search_roots+=("${mod_dir}/${sub}")
    done

    if [[ ${#search_roots[@]} -gt 0 ]]; then
        [[ -n "$(find "${search_roots[@]}" -name "nvidia.ko*" 2>/dev/null | head -n 1 || true)" ]]
    else
        [[ -n "$(find "$mod_dir" -maxdepth 5 -name "nvidia.ko*" 2>/dev/null | head -n 1 || true)" ]]
    fi
}

find_akmod_fail_log() {
    local kver="$1"
    [[ -d /var/cache/akmods ]] || return 0
    local fail_log=""
    fail_log="$(find /var/cache/akmods -maxdepth 3 -type f -mmin -10 \
        \( -name "*nvidia*${kver}*fail*" -o -name "*${kver}*nvidia*fail*" \) \
        2>/dev/null | sort -r | head -n 1 || true)"
    if [[ -n "$fail_log" ]]; then
        printf '%s' "$fail_log"
        return 0
    fi
    local general_log=""
    general_log="$(find /var/cache/akmods -maxdepth 2 -type f -name "akmods.log" -mmin -10 2>/dev/null | head -n 1 || true)"
    if [[ -n "$general_log" ]] && grep -qiE "(error|failed|failure).*${kver//./\\.}" "$general_log" 2>/dev/null; then
        printf '%s' "$general_log"
        return 0
    fi
    return 0
}

wait_nvidia_akmod() {
    local max_wait=300
    local elapsed=0
    local bar_width=24
    local running_kver latest_kver target_kver

    running_kver="$(uname -r)"
    latest_kver="$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-core 2>/dev/null | sort -V | tail -n 1 || true)"
    target_kver="${latest_kver:-$running_kver}"

    sleep 5

    local initial_busy=0 initial_built=0
    pgrep -f "(^|/)(akmods|akmodsbuild|kmodbuild|rpmbuild)([[:space:]]|$)" >/dev/null 2>&1 && initial_busy=1
    if rpm -q --whatprovides "kmod-nvidia-${target_kver}" >/dev/null 2>&1 || has_nvidia_ko_for_kver "$target_kver"; then
        initial_built=1
    fi
    if [[ $initial_built -eq 0 && $initial_busy -eq 0 ]] && command -v akmods >/dev/null 2>&1; then
        sudo mkdir -p /var/cache/akmods
        sudo akmods --kernels "$target_kver" >/var/cache/akmods/nitro-build-"${target_kver}".log 2>&1 &
    fi

    while [[ $elapsed -lt $max_wait ]]; do
        local busy=0
        if pgrep -f "(^|/)(akmods|akmodsbuild|kmodbuild|rpmbuild)([[:space:]]|$)" >/dev/null 2>&1; then
            busy=1
        fi

        local fail_logs=""
        fail_logs="$(find_akmod_fail_log "$target_kver")"

        local built=0
        if rpm -q --whatprovides "kmod-nvidia-${target_kver}" >/dev/null 2>&1 || has_nvidia_ko_for_kver "$target_kver"; then
            built=1
        fi

        if [[ -n "$fail_logs" && $busy -eq 0 ]]; then
            printf "\r${RED}[!] Обнаружен лог ошибки сборки akmods (%s). Хвост лога:\033[K${NC}\n" "$fail_logs"
            tail -n 15 "$fail_logs" 2>/dev/null || true
            return 1
        fi

        if [[ $built -eq 0 && $busy -eq 0 && $elapsed -ge 20 ]]; then
            printf "\r${RED}[!] Сборка akmods завершилась, но модуль NVIDIA для ядра %s не найден. Проверьте /var/cache/akmods/.\033[K${NC}\n" "$target_kver"
            return 1
        fi

        if [[ $built -eq 1 && $busy -eq 0 && $elapsed -ge 6 ]]; then
            if [[ "$target_kver" != "$running_kver" ]]; then
                printf "\r${GREEN}[✓] Модуль NVIDIA для нового ядра %s собран (%s сек; перезагрузите ноутбук).\033[K${NC}\n" "$target_kver" "$elapsed"
            else
                printf "\r${GREEN}[✓] Модуль NVIDIA для ядра %s собран (%s сек).\033[K${NC}\n" "$target_kver" "$elapsed"
            fi
            return 0
        fi

        local filled=$(( elapsed * bar_width / max_wait ))
        [[ $filled -gt $bar_width ]] && filled=$bar_width
        local empty=$(( bar_width - filled ))
        local bar=""
        if [[ $filled -gt 0 ]]; then
            bar+="$(repeat_char '#' "$filled")"
        fi
        if [[ $empty -gt 0 ]]; then
            bar+="$(repeat_char '-' "$empty")"
        fi

        local status_txt="ожидание akmods (${target_kver})"
        [[ $busy -eq 1 ]] && status_txt="сборка akmods (${target_kver})"
        [[ $built -eq 1 ]] && status_txt="модуль ${target_kver} собран, ожидание"

        printf "\r${CYAN}[%s] %3d/%3dс — %s\033[K${NC}" "$bar" "$elapsed" "$max_wait" "$status_txt"
        sleep 2
        elapsed=$(( elapsed + 2 ))
    done

    printf "\r${YELLOW}[!] Прошло %d сек. Если сборка akmods для ядра %s ещё идёт, дождитесь завершения перед перезагрузкой.\033[K${NC}\n" "$max_wait" "$target_kver"
}

configure_locale_and_timezone() {
    local target_user="$TARGET_USER"
    local target_group
    local target_home
    local skip_locale=0

    if id "$target_user" >/dev/null 2>&1; then
        target_group="$(id -gn "$target_user")"
        target_home="$(getent passwd "$target_user" | cut -d: -f6)"
    else
        target_group="$(id -gn "$USER")"
        target_home="$HOME"
    fi
    target_home="${target_home:-$HOME}"

    sudo dnf install -y glibc-langpack-uk glibc-langpack-ru

    if [[ -f /etc/locale.conf ]]; then
        sudo sed -i '/^LC_TIME=/d' /etc/locale.conf
    fi

    if ! localectl list-locales 2>/dev/null | grep -qiE '^ru_RU\.utf-?8$'; then
        printf "${YELLOW}[!] Локаль ru_RU.UTF-8 недоступна даже после установки glibc-langpack-ru — настройка локали пропущена, часовой пояс будет применён.${NC}\n"
        skip_locale=1
    fi

    if [[ $skip_locale -eq 1 ]]; then
        :
    elif localectl list-locales 2>/dev/null | grep -qiE '^uk_UA\.utf-?8$'; then
        sudo localectl set-locale \
            LANG="ru_RU.UTF-8" \
            LC_NUMERIC="uk_UA.UTF-8" \
            LC_MONETARY="uk_UA.UTF-8" \
            LC_PAPER="uk_UA.UTF-8" \
            LC_NAME="uk_UA.UTF-8" \
            LC_ADDRESS="uk_UA.UTF-8" \
            LC_TELEPHONE="uk_UA.UTF-8" \
            LC_MEASUREMENT="uk_UA.UTF-8"
        if ! grep -qiE '^LC_MONETARY="?uk_UA\.utf-?8"?$' /etc/locale.conf 2>/dev/null; then
            echo 'LC_MONETARY="uk_UA.UTF-8"' | sudo tee -a /etc/locale.conf >/dev/null
        fi
    else
        printf "${YELLOW}[!] Локаль uk_UA.UTF-8 недоступна в системе; применяем только ru_RU.UTF-8.${NC}\n"
        sudo sed -i '/^LC_/d' /etc/locale.conf 2>/dev/null || true
        sudo localectl set-locale LANG="ru_RU.UTF-8"
    fi
    if [[ -f /etc/locale.conf ]]; then
        sudo sed -i '/^LC_TIME=/d' /etc/locale.conf
    fi

    sudo timedatectl set-timezone "Europe/Kyiv"

    run_as_user mkdir -p "$target_home/.config"
    if [[ -f "$target_home/.config/plasma-localerc" && ! -e "$target_home/.config/plasma-localerc.pre-nitro.bak" ]]; then
        run_as_user cp -p "$target_home/.config/plasma-localerc" "$target_home/.config/plasma-localerc.pre-nitro.bak" || true
    fi
    run_as_user tee "$target_home/.config/plasma-localerc" >/dev/null <<'EOF'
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

    run_as_user rm -f "$target_home/.config/plasma-locale-settings.sh"
    if id "$target_user" >/dev/null 2>&1; then
        sudo chown "$target_user:$target_group" "$target_home/.config" "$target_home/.config/plasma-localerc"
    fi
}

configure_snapper_allow_users() {
    local cfg_file="/etc/snapper/configs/root"
    local desired_users="$1"
    [[ -f "$cfg_file" ]] || return 0

    if [[ -z "$desired_users" || "$desired_users" == "root" ]]; then
        return 0
    fi

    sudo python3 - "$cfg_file" "$desired_users" << 'PY'
import pathlib, re, sys

cfg_path = pathlib.Path(sys.argv[1])
desired = [u.strip() for u in sys.argv[2].split(",") if u.strip() and u.strip() != "root" and "<" not in u and ">" not in u]
if not desired:
    sys.exit(0)

text = cfg_path.read_text(encoding="utf-8", errors="replace")
match = re.search(r'(?m)^\s*ALLOW_USERS\s*=\s*"([^"]*)"', text)
current = []
if match:
    current = [
        u.strip()
        for u in re.split(r'[,\s]+', match.group(1))
        if u.strip() and u.strip() != "root" and "<" not in u and ">" not in u
    ]

merged = list(dict.fromkeys(current + desired))
new_line = f'ALLOW_USERS="{",".join(merged)}"'

if match:
    text = re.sub(r'(?m)^\s*ALLOW_USERS\s*=\s*"[^"]*"', new_line, text, count=1)
else:
    text = text.rstrip() + "\n" + new_line + "\n"

cfg_path.write_text(text, encoding="utf-8")
PY
}

# настройка автоснимков DNF5 через отдельные скрипты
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
    command -v restorecon >/dev/null 2>&1 && sudo restorecon -F /usr/local/bin/dnf-snapper-pre /usr/local/bin/dnf-snapper-post || true

    sudo mkdir -p /etc/dnf/libdnf5-plugins/actions.d
    sudo tee /etc/dnf/libdnf5-plugins/actions.d/snapper.actions >/dev/null <<'EOF'
pre_transaction::::/usr/local/bin/dnf-snapper-pre
post_transaction::::/usr/local/bin/dnf-snapper-post
EOF
}

wait_for_dnf_lock() {
    local max_wait=120
    local dnf_wait=0
    while pgrep -x "dnf" >/dev/null 2>&1 || pgrep -x "dnf5" >/dev/null 2>&1; do
        if [[ $dnf_wait -ge $max_wait ]]; then
            echo -e "${RED}Ошибка: пакетный менеджер DNF/DNF5 занят более ${max_wait} сек. Дождитесь завершения и повторите.${NC}" >&2
            return 1
        fi
        echo -e "${YELLOW}Ожидание освобождения пакетного менеджера DNF5 (${dnf_wait}/${max_wait}с)...${NC}"
        sleep 3
        dnf_wait=$((dnf_wait + 3))
    done
}

if [[ ! -r /dev/tty || ! -w /dev/tty ]]; then
    echo -e "${RED}Ошибка: требуется интерактивный терминал (TTY).${NC}" >&2
    exit 1
fi

if [[ $EUID -eq 0 && ( -z "${SUDO_USER:-}" || "$SUDO_USER" == "root" ) ]]; then
    echo -e "${RED}Ошибка: запустите скрипт от имени обычного пользователя (он сам запросит sudo) или через sudo от имени обычного пользователя.${NC}" >&2
    exit 1
fi

if [[ "$TARGET_USER" == "root" ]] || ! id "$TARGET_USER" >/dev/null 2>&1; then
    echo -e "${RED}Ошибка: не удалось определить обычного пользователя для ALLOW_USERS в Snapper (текущий: ${TARGET_USER}).${NC}" >&2
    exit 1
fi

USER_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
if [[ -z "$USER_HOME" || ! -d "$USER_HOME" ]]; then
    echo -e "${RED}Ошибка: не удалось определить домашний каталог пользователя ${TARGET_USER}.${NC}" >&2
    exit 1
fi

FED_REL="$(rpm -E %fedora 2>/dev/null || echo 43)"
net_ok=0
if curl -fsI --connect-timeout 5 --max-time 10 "https://mirrors.fedoraproject.org/metalink?repo=fedora-${FED_REL}&arch=x86_64" >/dev/null 2>&1; then
    net_ok=1
elif command -v ping >/dev/null 2>&1 && ping -c 1 -W 3 fedoraproject.org >/dev/null 2>&1; then
    net_ok=1
fi
if [[ $net_ok -eq 0 ]]; then
    echo -e "${RED}Ошибка: нет подключения к интернету (не удалось достучаться до fedoraproject.org). Проверьте сеть и повторите.${NC}" >&2
    exit 1
fi

free_mb=$(df -BM / | awk 'NR==2{gsub("M","",$4); print $4}')
if [[ "${free_mb:-0}" -lt 3072 ]]; then
    echo -e "${RED}Ошибка: на корневом разделе / свободно менее 3 ГБ (${free_mb:-0} МБ). Освободите место перед установкой.${NC}" >&2
    exit 1
fi

wait_for_dnf_lock

sudo -v
( while kill -0 "$PARENT_PID" 2>/dev/null; do sleep 50; sudo -n true 2>/dev/null || exit 0; done ) >/dev/null 2>&1 &
SUDO_PID=$!

check_ac_power() {
    local on_ac=0
    local ps_dir
    for ps_dir in /sys/class/power_supply/*; do
        [[ -d "$ps_dir" ]] || continue
        if [[ -f "$ps_dir/type" && "$(cat "$ps_dir/type" 2>/dev/null)" == "Mains" ]]; then
            if [[ -f "$ps_dir/online" && "$(cat "$ps_dir/online" 2>/dev/null)" == "1" ]]; then
                on_ac=1
                break
            fi
        fi
    done

    if [[ $on_ac -eq 0 ]] && ls /sys/class/power_supply/BAT* >/dev/null 2>&1; then
        echo -e "${YELLOW}[!] Внимание: ноутбук работает от батареи. Рекомендуется подключить блок питания перед обновлением и сборкой модуля NVIDIA.${NC}"
    fi
}

run_inhibited() {
    if command -v systemd-inhibit >/dev/null 2>&1; then
        systemd-inhibit --what=idle:sleep:handle-lid-switch \
            --who="Fedora Nitro Setup" \
            --why="System update and NVIDIA kernel module build" \
            --mode=block "$@"
    else
        "$@"
    fi
}

graceful_reboot() {
    local target_user="${TARGET_USER:-${SUDO_USER:-$USER}}"
    local target_uid=""
    target_uid="$(id -u "$target_user" 2>/dev/null || true)"

    if [[ -n "$target_uid" && "$target_user" != "root" && -S "/run/user/${target_uid}/bus" ]] && command -v qdbus6 >/dev/null 2>&1; then
        local dbus_addr="unix:path=/run/user/${target_uid}/bus"
        if [[ "$(id -un)" == "$target_user" ]]; then
            XDG_RUNTIME_DIR="/run/user/${target_uid}" DBUS_SESSION_BUS_ADDRESS="$dbus_addr" \
                qdbus6 org.kde.Shutdown /Shutdown logoutAndReboot >/dev/null 2>&1 && sleep 20 || true
        elif command -v runuser >/dev/null 2>&1; then
            runuser -u "$target_user" -- env XDG_RUNTIME_DIR="/run/user/${target_uid}" DBUS_SESSION_BUS_ADDRESS="$dbus_addr" \
                qdbus6 org.kde.Shutdown /Shutdown logoutAndReboot >/dev/null 2>&1 && sleep 20 || true
        fi
    fi

    systemctl reboot 2>/dev/null || sudo -n reboot 2>/dev/null || sudo reboot
}

is_no_answer() {
    local a="${1//[[:space:]]/}"
    case "$a" in
        [Nn]|[Nn][Oo]|н|Н|нет|Нет|НЕТ) return 0 ;;
        *) return 1 ;;
    esac
}

prompt_reboot_timer() {
    local timeout=15
    local reply=""
    local discard=""

    read -t 0.1 -n 4096 discard </dev/tty 2>/dev/null || true

    echo -e "\n${YELLOW}Перезагрузить ноутбук сейчас? [Y/n] (автоперезагрузка через ${timeout} сек, введите N + Enter для отмены перезагрузки): ${NC}"
    if read -t "$timeout" -r reply </dev/tty 2>/dev/null; then
        if is_no_answer "$reply"; then
            echo -e "${CYAN}Автоперезагрузка отменена. Вы можете перезагрузить ноутбук позже через пункт 5 меню.${NC}"
            return 0
        fi
    else
        echo ""
    fi

    echo -e "${GREEN}Выполняется перезагрузка ноутбука...${NC}"
    graceful_reboot
}

echo -e "${CYAN}======================================================================${NC}"
echo -e "${CYAN}  ЭТАП 1: БАЗОВАЯ НАСТРОЙКА, NVIDIA И ТВИКИ (ACER NITRO V15-51)       ${NC}"
echo -e "${CYAN}======================================================================${NC}"
check_ac_power

STEP="настройка DNF5"
echo -e "\n${YELLOW}[1/8] Настройка пакетного менеджера DNF5 ([main], defaultyes, IPv4, 5 потоков)...${NC}"
DNF_CONF="/etc/dnf/dnf.conf"
sudo touch "$DNF_CONF"
grep -q "^\[main\]" "$DNF_CONF" || echo "[main]" | sudo tee -a "$DNF_CONF" >/dev/null

for param in "defaultyes=True" "ip_resolve=4" "max_parallel_downloads=5"; do
    key="${param%%=*}"
    val="${param#*=}"
    sudo python3 - "$DNF_CONF" "$key" "$val" << 'PY'
import sys, pathlib, re
path, key, val = sys.argv[1], sys.argv[2], sys.argv[3]
p = pathlib.Path(path)
lines = p.read_text(encoding="utf-8", errors="replace").splitlines() if p.exists() else []
pattern = re.compile(rf"^\s*{re.escape(key)}\s*=")
replaced = False
out = []
for line in lines:
    if pattern.match(line):
        out.append(f"{key}={val}")
        replaced = True
    else:
        out.append(line)
if not replaced:
    out.append(f"{key}={val}")
p.write_text("\n".join(out) + "\n", encoding="utf-8")
PY
done

STEP="ограничение зеркал Fedora по региону"
echo -e "\n${YELLOW}[1.5/8] Ограничение зеркал Fedora по региону (country=eu)...${NC}"
MIRROR_COUNTRY="eu"

if sudo dnf5 config-manager setopt "fedora.metalink=https://mirrors.fedoraproject.org/metalink?repo=fedora-\$releasever&arch=\$basearch&country=${MIRROR_COUNTRY}" 2>/dev/null; then
    echo -e "${CYAN}[i] metalink для fedora ограничен регионом: ${MIRROR_COUNTRY}${NC}"
else
    echo -e "${YELLOW}[!] Не удалось настроить metalink для fedora (возможно, репозиторий ещё не готов).${NC}"
fi

if sudo dnf5 config-manager setopt "updates.metalink=https://mirrors.fedoraproject.org/metalink?repo=updates-released-f\$releasever&arch=\$basearch&country=${MIRROR_COUNTRY}" 2>/dev/null; then
    echo -e "${CYAN}[i] metalink для updates ограничен регионом: ${MIRROR_COUNTRY}${NC}"
else
    echo -e "${YELLOW}[!] Не удалось настроить metalink для updates.${NC}"
fi

sudo dnf clean all >/dev/null 2>&1 || true
echo -e "${CYAN}[i] Кэш DNF сброшен. При следующем dnf upgrade будут использоваться зеркала региона ${MIRROR_COUNTRY}.${NC}"

STEP="подключение репозиториев RPM Fusion"
echo -e "\n${YELLOW}[2/8] Подключение репозиториев RPM Fusion (Free и Nonfree)...${NC}"
FEDORA_VER=$(rpm -E %fedora)
sudo dnf install -y \
    "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${FEDORA_VER}.noarch.rpm" \
    "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${FEDORA_VER}.noarch.rpm"
sudo dnf install -y rpmfusion-free-appstream-data rpmfusion-nonfree-appstream-data || true
sudo dnf config-manager setopt fedora-cisco-openh264.enabled=1 || true
for repo_id in rpmfusion-free rpmfusion-free-updates rpmfusion-nonfree rpmfusion-nonfree-updates; do
    if dnf repolist --all 2>/dev/null | awk '{print $1}' | grep -qx "$repo_id"; then
        sudo dnf config-manager setopt "${repo_id}.enabled=1" || true
    fi
done

for rawhide_repo in rpmfusion-free-rawhide rpmfusion-nonfree-rawhide; do
    if dnf repolist --all 2>/dev/null | awk '{print $1}' | grep -qx "$rawhide_repo"; then
        sudo dnf config-manager setopt "${rawhide_repo}.enabled=0" || true
    fi
done

STEP="обновление системы, локаль/часовой пояс и настройка Btrfs Assistant + Snapper"
STEP_TS=$SECONDS
echo -e "\n${YELLOW}[3/8] Настройка локали/часового пояса, обновление системы и Snapper...${NC}"
configure_locale_and_timezone
run_inhibited sudo dnf upgrade -y --refresh
sudo dnf install -y btrfs-assistant snapper libdnf5-plugin-actions git
if ! rpm -q libdnf5-plugin-actions >/dev/null 2>&1; then
    echo -e "${YELLOW}[!] libdnf5-plugin-actions не установлен — автоснимки DNF5 не будут работать. Проверьте репозитории.${NC}"
fi

DOCS_BASE="$USER_HOME/Документы"
[[ -d "$DOCS_BASE" ]] || DOCS_BASE="$USER_HOME/Documents"
REPO_TARGET="$DOCS_BASE/Fedora"
if [[ ! -d "$REPO_TARGET" && ! -d "$USER_HOME/Fedora" ]]; then
    run_as_user mkdir -p "$DOCS_BASE"
    run_as_user env GIT_TERMINAL_PROMPT=0 timeout 30 git clone https://github.com/Slemen/Fedora.git "$REPO_TARGET" >/dev/null 2>&1 || true
fi

if [[ ! -f /etc/snapper/configs/root ]]; then
    sudo snapper -c root create-config /
fi
configure_snapper_allow_users "$TARGET_USER"
if ! sudo snapper -c root get-config 2>/dev/null | grep -q "ALLOW_USERS.*\b${TARGET_USER}\b"; then
    echo -e "${YELLOW}[!] ALLOW_USERS пуст — добавляем ${TARGET_USER} вручную.${NC}"
    sudo snapper -c root set-config ALLOW_USERS="$TARGET_USER"
fi
sudo systemctl enable --now snapper-cleanup.timer
sudo systemctl enable --now snapper-timeline.timer 2>/dev/null || true

configure_snapper_dnf_hook

if [[ -x /usr/local/bin/dnf-snapper-pre && -x /usr/local/bin/dnf-snapper-post && -f /etc/dnf/libdnf5-plugins/actions.d/snapper.actions ]]; then
    echo -e "${CYAN}[i] Автоснимки DNF5 настроены через /usr/local/bin/dnf-snapper-{pre,post}.${NC}"
else
    echo -e "${YELLOW}[!] Не удалось создать хук автоснимков DNF5 — проверьте /usr/local/bin/dnf-snapper-* и /etc/dnf/libdnf5-plugins/actions.d/snapper.actions.${NC}"
fi
echo -e "${GREEN}✔ Обновление системы, локаль и Snapper настроены за $(format_duration $(( SECONDS - STEP_TS ))).${NC}"

STEP="установка графического стека NVIDIA, Vulkan и Intel Media Driver"
STEP_TS=$SECONDS
echo -e "\n${YELLOW}[4/8] Установка драйвера NVIDIA, CUDA, Vulkan и intel-media-driver...${NC}"
run_inhibited sudo dnf install -y \
    kernel-devel akmod-nvidia xorg-x11-drv-nvidia-cuda xorg-x11-drv-nvidia-libs.i686 \
    vulkan-loader vulkan-loader.i686 mesa-vulkan-drivers.i686 vulkan-tools mesa-demos intel-media-driver
sudo dnf mark user akmod-nvidia
if dnf info intel-vpl-gpu-rt >/dev/null 2>&1; then
    sudo dnf install -y intel-vpl-gpu-rt || true
fi
wait_nvidia_akmod
echo -e "${GREEN}✔ Графический стек NVIDIA и сборка модуля завершены за $(format_duration $(( SECONDS - STEP_TS ))).${NC}"

STEP="применение ядерных твиков sysctl, CAKE + BBR и отключение энергосбережения Wi-Fi"
echo -e "\n${YELLOW}[5/8] Применение ядерных твиков sysctl (CAKE + BBR) и Wi-Fi powersave off...${NC}"
sudo tee /etc/modules-load.d/network-tuning.conf > /dev/null << 'EOF'
tcp_bbr
sch_cake
EOF
sudo tee /etc/modules-load.d/ntsync.conf > /dev/null << 'EOF'
ntsync
EOF
sudo modprobe tcp_bbr
sudo modprobe sch_cake
sudo modprobe ntsync 2>/dev/null || true
echo -e "${CYAN}[i] NTSYNC: модуль включён вручную. В Fedora 45+ он также может включаться автоматически при установке Steam/Wine — дублирование безвредно.${NC}"

sudo tee /etc/sysctl.d/99-nitro-tweaks.conf > /dev/null << 'EOF'
# Оптимизация работы со сжатой памятью ZRAM и кэшем ФС.
# ВНИМАНИЕ: swappiness=180 рассчитан на активный ZRAM (Fedora включает его по умолчанию).
# Без ZRAM или при большом объёме ОЗУ такое значение может увеличить нагрузку на диск.
vm.swappiness = 180
vm.max_map_count = 2147483642
vm.vfs_cache_pressure = 50
vm.compaction_proactiveness = 0

# Снижение накладных расходов CPU и устранение фризов от split-lock в играх.
# ВНИМАНИЕ: split_lock_mitigate=0 отключает защиту ядра от split-lock (мера
# стабильности/безопасности на некоторых CPU). На i5-13420H автор проверял — стабильно,
# но при странностях в играх/античитах верните значение в 1.
kernel.nmi_watchdog = 0
kernel.split_lock_mitigate = 0

# Сетевой стек CAKE + BBR для минимального джиттера в онлайн-играх
net.core.default_qdisc = cake
net.ipv4.tcp_congestion_control = bbr
EOF
sudo sysctl --system

sudo mkdir -p /etc/NetworkManager/conf.d
sudo tee /etc/NetworkManager/conf.d/wifi-powersave-off.conf > /dev/null << 'EOF'
[connection]
wifi.powersave = 2
EOF
sudo systemctl restart NetworkManager

STEP="применение игровых правил udev (ntsync)"
echo -e "\n${YELLOW}[6/8] Применение правил udev для ntsync...${NC}"
sudo tee /etc/udev/rules.d/99-gaming-optimizations.rules > /dev/null << 'EOF'
KERNEL=="ntsync", MODE="0660", TAG+="uaccess"
EOF
sudo udevadm control --reload-rules && sudo udevadm trigger

STEP="ограничение размера логов journald"
echo -e "\n${YELLOW}[7/8] Ограничение размера системных логов journald (150 МБ)...${NC}"
sudo mkdir -p /etc/systemd/journald.conf.d
sudo tee /etc/systemd/journald.conf.d/99-size-limit.conf > /dev/null << 'EOF'
[Journal]
SystemMaxUse=150M
RuntimeMaxUse=50M
EOF
sudo systemctl restart systemd-journald

STEP="блокировка аппаратного таймера iTCO_wdt"
echo -e "\n${YELLOW}[8/8] Надёжная блокировка аппаратного таймера iTCO_wdt...${NC}"
sudo tee /etc/modprobe.d/watchdog.conf > /dev/null << 'EOF'
blacklist iTCO_wdt
blacklist iTCO_vendor_support
install iTCO_wdt /bin/true
install iTCO_vendor_support /bin/true
EOF
sudo modprobe -r iTCO_wdt iTCO_vendor_support 2>/dev/null || true

sudo grubby --update-kernel=ALL --remove-args="modprobe.blacklist=iTCO_wdt,iTCO_vendor_support"
sudo grubby --update-kernel=ALL --args="modprobe.blacklist=iTCO_wdt,iTCO_vendor_support"

FINISHED=1
ELAPSED_SEC=$(( SECONDS - START_TS ))
ELAPSED_M=$(( ELAPSED_SEC / 60 ))
ELAPSED_S=$(( ELAPSED_SEC % 60 ))
NV_VER="$(rpm -q --queryformat '%{VERSION}-%{RELEASE}' akmod-nvidia 2>/dev/null || echo 'не установлен')"
NET_ALGO="$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || echo 'n/a') + $(sysctl -n net.core.default_qdisc 2>/dev/null || echo 'n/a')"
TZ_NOW="$(timedatectl show --property=Timezone --value 2>/dev/null || echo 'n/a')"
echo -e "\n${GREEN}======================================================================${NC}"
echo -e "${GREEN}  ЭТАП 1 ЗАВЕРШЁН! Модуль NVIDIA проверен — перед запуском Этапа 2   ${NC}"
echo -e "${GREEN}  необходима перезагрузка ноутбука.                                  ${NC}"
echo -e "${GREEN}======================================================================${NC}"
echo -e "${CYAN}  Сводка Этапа 1:${NC}"
REPO_INF="не клонирован"
[[ -d "$REPO_TARGET/.git" ]] && REPO_INF="склонирован ($REPO_TARGET)"
SNAP_NUM="$(sudo -n snapper -c root list 2>/dev/null | awk -F'[|│]' 'NR>2 && $1 !~ /^[[:space:]]*0[[:space:]]*$/ {n=$1} END{gsub(/ /,"",n); print n}' || true)"
echo -e "    • Время выполнения : ${ELAPSED_M}м ${ELAPSED_S}с"
echo -e "    • Драйвер NVIDIA   : akmod-nvidia ${NV_VER}"
echo -e "    • Сеть и время     : ${NET_ALGO} | TZ: ${TZ_NOW}"
if [[ -n "$SNAP_NUM" ]]; then
    SNAP_INFO="последний снимок: #$SNAP_NUM"
else
    SNAP_INFO="снимков пока нет (создайте в Btrfs Assistant)"
fi
echo -e "    • Репо и Snapper   : ${REPO_INF} | ${SNAP_INFO}"
echo -e "    • Автоснимки DNF5  : /usr/local/bin/dnf-snapper-{pre,post} + snapper.actions"
echo -e "    • Зеркала Fedora   : регион ${MIRROR_COUNTRY} (override через dnf5 config-manager)"
prompt_reboot_timer
