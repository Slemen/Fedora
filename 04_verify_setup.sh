#!/usr/bin/env bash
set -uo pipefail

# ==============================================================================
# ЭТАП 4: ДИАГНОСТИКА НАСТРОЙКИ FEDORA KDE (ACER NITRO V15-51)
# ==============================================================================

GREEN='\033[0;32m'
RED='\033[0;31m'
CYAN='\033[0;36m'
NC='\033[0m'

PASS=0
FAIL=0
FAILED_ITEMS=()

ok()   { echo -e "${GREEN}[ OK ]${NC} $1"; ((++PASS)); }
# номер пункта передаётся явно вторым аргументом
fail() { echo -e "${RED}[FAIL]${NC} $1"; ((++FAIL)); FAILED_ITEMS+=("$2"); }

resolve_target_user() {
    local candidate="${SUDO_USER:-${USER:-$(id -un)}}"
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
# защита от запуска от root без обычного пользователя
if [[ "$TARGET_USER" == "root" ]] || ! id "$TARGET_USER" >/dev/null 2>&1; then
    echo -e "${RED}Ошибка: запустите диагностику от имени обычного пользователя (не root и не через sudo без SUDO_USER).${NC}" >&2
    exit 1
fi

USER_HOME="$(getent passwd "$TARGET_USER" 2>/dev/null | cut -d: -f6)"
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

if [[ $EUID -ne 0 ]]; then
    echo -e "${CYAN}Для полной проверки системных конфигураций требуются права администратора.${NC}"
    if [[ -r /dev/tty && -w /dev/tty ]]; then
        sudo -v </dev/tty
    else
        sudo -v
    fi
fi

echo -e "${CYAN}======================================================================${NC}"
echo -e "${CYAN}  ДИАГНОСТИКА СИСТЕМЫ FEDORA KDE ДЛЯ ACER NITRO V15-51 (16 ПУНКТОВ)   ${NC}"
echo -e "${CYAN}======================================================================${NC}\n"

RUNNING_KVER="$(uname -r)"
LATEST_KVER="$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-core 2>/dev/null | sort -V | tail -n 1 || true)"
if [[ -n "$LATEST_KVER" && "$LATEST_KVER" != "$RUNNING_KVER" ]]; then
    echo -e "${RED}[!] ВНИМАНИЕ: Система работает на старом ядре (${RUNNING_KVER}), установлено новое (${LATEST_KVER}).${NC}"
    echo -e "${RED}    Перезагрузите ноутбук (пункт 5 меню), иначе проверки NVIDIA, ntsync, iTCO_wdt и DAMX могут дать FAIL.${NC}\n"
fi

LSMOD_OUT="$(lsmod 2>/dev/null || true)"

# 1. DNF5 и RPM Fusion
has_rpmfusion_repo() {
    local repo_file
    if dnf repolist --enabled 2>/dev/null | grep -iE 'rpmfusion-(free|nonfree)' >/dev/null; then
        return 0
    fi

    for repo_file in /etc/yum.repos.d/rpmfusion-*.repo /usr/share/dnf5/repos.d/rpmfusion-*.repo; do
        if [[ -f "$repo_file" ]] && grep -qE '^[[:space:]]*enabled[[:space:]]*=[[:space:]]*1([[:space:]]|$)' "$repo_file" 2>/dev/null; then
            return 0
        fi
    done

    return 1
}

appstream_extra=""
if rpm -q rpmfusion-free-appstream-data >/dev/null 2>&1 && rpm -q rpmfusion-nonfree-appstream-data >/dev/null 2>&1; then
    appstream_extra=" + AppStream-данные (Free/Nonfree)"
fi

dnf_cfg_dump="$(dnf5 --dump-main-config 2>/dev/null || dnf --dump-main-config 2>/dev/null || true)"
dnf_cfg_ok=0
if [[ -n "$dnf_cfg_dump" ]]; then
    if grep -qiE '^[[:space:]]*defaultyes[[:space:]]*=[[:space:]]*(1|true|yes)[[:space:]]*$' <<< "$dnf_cfg_dump" && \
       grep -qiE '^[[:space:]]*ip_resolve[[:space:]]*=[[:space:]]*(4|ipv4)[[:space:]]*$' <<< "$dnf_cfg_dump" && \
       grep -qE '^[[:space:]]*max_parallel_downloads[[:space:]]*=[[:space:]]*5[[:space:]]*$' <<< "$dnf_cfg_dump"; then
        dnf_cfg_ok=1
    fi
elif grep -qE '^[[:space:]]*\[main\]' /etc/dnf/dnf.conf 2>/dev/null && \
     grep -qiE '^[[:space:]]*defaultyes[[:space:]]*=[[:space:]]*(1|true|yes)[[:space:]]*$' /etc/dnf/dnf.conf 2>/dev/null && \
     grep -qiE '^[[:space:]]*ip_resolve[[:space:]]*=[[:space:]]*(4|ipv4)[[:space:]]*$' /etc/dnf/dnf.conf 2>/dev/null && \
     grep -qE '^[[:space:]]*max_parallel_downloads[[:space:]]*=[[:space:]]*5[[:space:]]*$' /etc/dnf/dnf.conf 2>/dev/null; then
    dnf_cfg_ok=1
fi

if [[ "$dnf_cfg_ok" -eq 1 ]] && has_rpmfusion_repo; then
    ok " 1. DNF5 настроен ([main], defaultyes, IPv4, 5 потоков) и репозитории RPM Fusion подключены${appstream_extra}"
else
    fail " 1. Настройки DNF5 или репозитории RPM Fusion не активны" "1"
fi

# 2. Btrfs Assistant, Snapper и автоснимки DNF5
snapper_user_ok=0
snapper_cfg_exists=0
if sudo test -f /etc/snapper/configs/root; then
    snapper_cfg_exists=1
    # Прямое чтение файла надёжнее и быстрее, чем парсинг вывода snapper get-config
    allow_users_val="$(sudo awk -F'"' '/^[[:space:]]*ALLOW_USERS=/{print $2; exit}' /etc/snapper/configs/root 2>/dev/null || true)"
    allow_users_arr=()
    IFS=', ' read -ra allow_users_arr <<< "$allow_users_val" || true
    for u in "${allow_users_arr[@]}"; do
        [[ -n "$u" ]] || continue
        if [[ "$u" == "$TARGET_USER" ]]; then
            snapper_user_ok=1
            break
        fi
    done
fi

# хук DNF5: должны быть и .actions, и оба скрипта, и пакет libdnf5-plugin-actions
snapper_hook_ok=0
snapper_actions_file=""
if [[ -f /etc/dnf/libdnf5-plugins/actions.d/snapper.actions ]]; then
    snapper_actions_file="/etc/dnf/libdnf5-plugins/actions.d/snapper.actions"
elif [[ -f /usr/share/dnf5/libdnf5-plugins/actions.d/snapper.actions ]]; then
    snapper_actions_file="/usr/share/dnf5/libdnf5-plugins/actions.d/snapper.actions"
fi
if [[ -n "$snapper_actions_file" ]] && \
   [[ -x /usr/local/bin/dnf-snapper-pre ]] && \
   [[ -x /usr/local/bin/dnf-snapper-post ]] && \
   rpm -q libdnf5-plugin-actions >/dev/null 2>&1; then
    snapper_hook_ok=1
fi

snapper_timers_ok=0
if systemctl is-enabled --quiet snapper-cleanup.timer 2>/dev/null; then
    snapper_timers_ok=1
fi

if command -v btrfs-assistant >/dev/null 2>&1 && \
   [[ "$snapper_cfg_exists" -eq 1 ]] && \
   [[ "$snapper_user_ok" -eq 1 ]] && \
   [[ "$snapper_hook_ok" -eq 1 ]] && \
   [[ "$snapper_timers_ok" -eq 1 ]]; then
    ok " 2. Btrfs Assistant, Snapper (root + ALLOW_USERS), таймер очистки и рабочий хук DNF5 настроены"
else
    fail " 2. Btrfs Assistant, конфиг Snapper, ALLOW_USERS, таймер или хук DNF5 не настроены" "2"
fi

# 3. Графический стек (NVIDIA + intel-media-driver + Vulkan с учётом RTD3)
nvidia_ok=0
if grep -qE '^nvidia(_drm|_modeset)?[[:space:]]' <<< "$LSMOD_OUT"; then
    nvidia_ok=1
elif command -v nvidia-smi >/dev/null 2>&1; then
    if nvidia-smi -L >/dev/null 2>&1 || { sleep 1; nvidia-smi -L >/dev/null 2>&1; }; then
        nvidia_ok=1
    fi
fi

if [[ "$nvidia_ok" -eq 1 ]] && \
   rpm -q xorg-x11-drv-nvidia-libs.i686 >/dev/null 2>&1 && \
   rpm -q intel-media-driver >/dev/null 2>&1 && \
   rpm -q vulkan-loader >/dev/null 2>&1 && \
   rpm -q vulkan-tools >/dev/null 2>&1 && \
   rpm -q mesa-demos >/dev/null 2>&1; then
    ok " 3. Графический стек активен (NVIDIA + 32-bit libs + intel-media-driver + Vulkan + vulkan-tools + mesa-demos)"
else
    fail " 3. Драйвер NVIDIA не активен или отсутствуют xorg-x11-drv-nvidia-libs.i686 / intel-media-driver / vulkan-loader / vulkan-tools / mesa-demos" "3"
fi

# 4. ZRAM
if swapon --show 2>/dev/null | grep "zram" >/dev/null; then
    ok " 4. Сжатая память ZRAM активна"
else
    fail " 4. ZRAM не активен (проверьте swapon --show)" "4"
fi

# 5. Сетевой планировщик CAKE + BBR и Wi-Fi powersave off
if [[ "$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)" == "bbr" ]] && \
   [[ "$(sysctl -n net.core.default_qdisc 2>/dev/null)" == "cake" ]] && \
   [[ -f /etc/NetworkManager/conf.d/wifi-powersave-off.conf ]]; then
    ok " 5. Сеть: CAKE + BBR активны, энергосбережение Wi-Fi отключено"
else
    fail " 5. Сетевой стек CAKE + BBR или правило Wi-Fi powersave не применены" "5"
fi

# 6. Ядерные твики памяти и CPU
if [[ "$(sysctl -n vm.swappiness 2>/dev/null)" == "180" ]] && \
   [[ "$(sysctl -n vm.max_map_count 2>/dev/null)" == "2147483642" ]] && \
   [[ "$(sysctl -n vm.vfs_cache_pressure 2>/dev/null)" == "50" ]] && \
   [[ "$(sysctl -n vm.compaction_proactiveness 2>/dev/null)" == "0" ]] && \
   [[ "$(sysctl -n kernel.nmi_watchdog 2>/dev/null)" == "0" ]] && \
   [[ "$(sysctl -n kernel.split_lock_mitigate 2>/dev/null)" == "0" ]]; then
    ok " 6. Ядерные твики памяти и CPU (swappiness=180, max_map_count, vfs_cache=50, compaction=0, nmi_watchdog=0, split_lock=0) применены"
else
    fail " 6. Ядерные твики sysctl применены не полностью" "6"
fi

# 7. Устройство ntsync и udev
# OK только если настроены И udev-правила, И modules-load; отдельно различаем наличие /dev/ntsync
ntsync_udev_ok=0
if [[ -f /etc/udev/rules.d/99-gaming-optimizations.rules ]] && \
   grep -q "ntsync" /etc/udev/rules.d/99-gaming-optimizations.rules; then
    ntsync_udev_ok=1
fi
ntsync_modload_ok=0
if [[ -f /etc/modules-load.d/ntsync.conf ]] || \
   [[ -f /usr/lib/modules-load.d/ntsync.conf ]]; then
    ntsync_modload_ok=1
fi

if [[ "$ntsync_udev_ok" -eq 1 && "$ntsync_modload_ok" -eq 1 ]]; then
    if [[ -c /dev/ntsync ]]; then
        ok " 7. NTSYNC: udev-правила применены, /dev/ntsync доступен"
    else
        ok " 7. NTSYNC: настроен (udev + modules-load), /dev/ntsync появится при первом запуске игры"
    fi
else
    fail " 7. NTSYNC настроен не полностью: udev=${ntsync_udev_ok}, modules-load=${ntsync_modload_ok}, /dev/ntsync=$([[ -c /dev/ntsync ]] && echo yes || echo no)" "7"
fi

# 8. Лимит логов journald
if [[ -f /etc/systemd/journald.conf.d/99-size-limit.conf ]]; then
    ok " 8. Лимит размера логов systemd-journald (150 МБ) настроен"
else
    fail " 8. Лимит логов journald не применён" "8"
fi

# 9. Кодеки FFmpeg, Bluetooth-аудио и драйвер VA-API NVIDIA
missing_9=()
if ! command -v ffmpeg >/dev/null 2>&1 || ! rpm -q ffmpeg >/dev/null 2>&1; then
    missing_9+=("ffmpeg")
fi
if ! rpm -q libva-nvidia-driver >/dev/null 2>&1 && ! rpm -q nvidia-vaapi-driver >/dev/null 2>&1; then
    missing_9+=("libva-nvidia-driver/nvidia-vaapi-driver")
fi
for pkg in libfreeaptx libldac fdk-aac; do
    rpm -q "$pkg" >/dev/null 2>&1 || missing_9+=("$pkg")
done
if [[ ${#missing_9[@]} -eq 0 ]]; then
    ok " 9. Полные кодеки FFmpeg, Bluetooth-кодеки (aptx/ldac/aac) и VA-API NVIDIA установлены"
else
    fail " 9. Не установлены компоненты: ${missing_9[*]}" "9"
fi

# 10. PipeWire
if [[ -f "$USER_HOME/.config/pipewire/pipewire.conf.d/99-gaming-latency.conf" ]] && \
   grep -q "default.clock.rate = 48000" "$USER_HOME/.config/pipewire/pipewire.conf.d/99-gaming-latency.conf" 2>/dev/null; then
    ok "10. Конфигурация PipeWire (48000 Гц) создана"
else
    fail "10. Отсутствует или неверно настроен конфиг PipeWire" "10"
fi

# 11. Игровое окружение, враппер nvgame и базовые утилиты (Git, Kate, ADB)
missing_11=()
command -v steam >/dev/null 2>&1 || missing_11+=("steam")
command -v gamemoderun >/dev/null 2>&1 || missing_11+=("gamemoderun")
command -v mangohud >/dev/null 2>&1 || missing_11+=("mangohud")
if [[ ! -f "$USER_HOME/.config/MangoHud/MangoHud.conf" ]] || \
   ! grep -qE '^[[:space:]]*gamemode([[:space:]]|$)' "$USER_HOME/.config/MangoHud/MangoHud.conf" 2>/dev/null; then
    missing_11+=("MangoHud.conf (без gamemode)")
fi
if [[ ! -x /usr/local/bin/nvgame ]]; then
    missing_11+=("/usr/local/bin/nvgame")
else
    grep -q 'DXVK_STATE_CACHE_PATH="$HOME/.cache/dxvk"' /usr/local/bin/nvgame 2>/dev/null \
        || missing_11+=("nvgame: устаревший DXVK_STATE_CACHE_PATH (перезапустите Этап 2)")
    grep -q 'EUID -eq 0' /usr/local/bin/nvgame 2>/dev/null \
        || missing_11+=("nvgame: нет защиты от запуска от root (перезапустите Этап 2)")
    grep -q 'mangohud' /usr/local/bin/nvgame 2>/dev/null \
        || missing_11+=("nvgame: не добавлен запуск mangohud (перезапустите Этап 2)")
fi
for bin_name in git kate adb; do
    command -v "$bin_name" >/dev/null 2>&1 || missing_11+=("$bin_name")
done
if [[ ${#missing_11[@]} -eq 0 ]]; then
    ok "11. Игровое окружение (Steam, GameMode, MangoHud, nvgame) и утилиты (Git, Kate, ADB) установлены"
else
    fail "11. Не найдены/не установлены: ${missing_11[*]}" "11"
fi

# 12. Блокировка iTCO_wdt
if grep -q "blacklist iTCO_wdt" /etc/modprobe.d/watchdog.conf 2>/dev/null && \
   grep -qE '(^|[[:space:]])modprobe\.blacklist=[^[:space:]]*iTCO_wdt' /proc/cmdline 2>/dev/null && \
   ! grep -q "^iTCO_wdt[[:space:]]" <<< "$LSMOD_OUT"; then
    ok "12. Аппаратный таймер iTCO_wdt заблокирован (modprobe + GRUB)"
else
    fail "12. Модуль iTCO_wdt не заблокирован в GRUB или всё ещё загружен (проверьте перезагрузку)" "12"
fi

# 13. Профиль Konsole, Fish, Starship и Nano
FONTS_LIST="$(run_as_user fc-list : family 2>/dev/null || true)"
FISH_PROFILE="$USER_HOME/.local/share/konsole/Fish.profile"
missing_13=()
grep -q "DefaultProfile=Fish.profile" "$USER_HOME/.config/konsolerc" 2>/dev/null || missing_13+=("DefaultProfile=Fish.profile в konsolerc")
[[ -f "$USER_HOME/.local/share/konsole/Newbl1nk.colorscheme" ]] || missing_13+=("схема Newbl1nk.colorscheme")
[[ -f "$FISH_PROFILE" ]] || missing_13+=("профиль Fish.profile")
grep -qE "^Font=JetBrainsMono Nerd Font,[0-9]+," "$FISH_PROFILE" 2>/dev/null || missing_13+=("шрифт JetBrainsMono Nerd Font в Fish.profile")
grep -qi "JetBrainsMono Nerd Font" <<< "$FONTS_LIST" || missing_13+=("шрифт JetBrainsMono Nerd Font")
command -v fish >/dev/null 2>&1 || missing_13+=("fish")
command -v starship >/dev/null 2>&1 || missing_13+=("starship")
[[ -f "$USER_HOME/.nanorc" ]] || missing_13+=("~/.nanorc")
if [[ ${#missing_13[@]} -eq 0 ]]; then
    ok "13. Терминал: Konsole (Fish + 10pt + Newbl1nk + Nerd Font), Starship и Nano настроены"
else
    fail "13. Не хватает/не настроено: ${missing_13[*]}" "13"
fi

# 14. Div Acer Manager Max (DAMX), модуль ядра linuwu_sense и автопересборка на новом ядре
missing_14=()
if ! command -v DAMX >/dev/null 2>&1 && [[ ! -x /usr/bin/DAMX ]]; then
    missing_14+=("DAMX не найден")
fi
grep -q "^linuwu_sense[[:space:]]" <<< "$LSMOD_OUT" || missing_14+=("модуль linuwu_sense не загружен")
[[ -d /usr/src/linuwu-sense ]] || missing_14+=("исходники /usr/src/linuwu-sense отсутствуют")
systemctl is-enabled --quiet linuwu-sense-rebuild.service 2>/dev/null || missing_14+=("сервис автопересборки выключен")
if [[ ${#missing_14[@]} -eq 0 ]]; then
    ok "14. Div Acer Manager Max (DAMX), linuwu_sense и автопересборка на новом ядре активны"
else
    missing_14_str="$(printf ', %s' "${missing_14[@]}")"
    missing_14_str="${missing_14_str:2}"
    fail "14. ${missing_14_str}" "14"
fi

# 15. Состояние служб systemd
FAILED_UNITS=$(systemctl --failed --no-legend 2>/dev/null | grep -c . || true)
if [[ "$FAILED_UNITS" -eq 0 ]]; then
    ok "15. Упавшие системные службы (systemd failed units) отсутствуют"
else
    fail "15. Обнаружены упавшие службы systemd ($FAILED_UNITS шт.)" "15"
fi

# 16. Локаль (ru_RU интерфейс и время, uk_UA форматы) и часовой пояс Europe/Kyiv
CURRENT_TZ="$(timedatectl show --property=Timezone --value 2>/dev/null || true)"
if [[ "$CURRENT_TZ" == "Europe/Kyiv" ]] && \
   grep -qiE '^LANG="?ru_RU\.utf-?8"?$' /etc/locale.conf 2>/dev/null && \
   grep -qiE '^LC_MONETARY="?uk_UA\.utf-?8"?$' /etc/locale.conf 2>/dev/null && \
   ( ! grep -q "^LC_TIME=" /etc/locale.conf 2>/dev/null || \
     grep -qiE '^LC_TIME="?ru_RU\.utf-?8"?$' /etc/locale.conf 2>/dev/null ) && \
   grep -qiE '^LANG="?ru_RU\.utf-?8"?$' "$USER_HOME/.config/plasma-localerc" 2>/dev/null && \
   grep -qiE '^LC_MONETARY="?uk_UA\.utf-?8"?$' "$USER_HOME/.config/plasma-localerc" 2>/dev/null && \
   ( ! grep -q "^LC_TIME=" "$USER_HOME/.config/plasma-localerc" 2>/dev/null || \
     grep -qiE '^LC_TIME="?ru_RU\.utf-?8"?$' "$USER_HOME/.config/plasma-localerc" 2>/dev/null ); then
    ok "16. Локаль (ru_RU интерфейс и время, uk_UA форматы) и часовой пояс Europe/Kyiv настроены"
else
    fail "16. Проверьте часовой пояс (Europe/Kyiv), /etc/locale.conf и ~/.config/plasma-localerc" "16"
fi

echo -e "\n${CYAN}======================================================================${NC}"
echo -e "  ИТОГ ПРОВЕРКИ: ${GREEN}УСПЕШНО: ${PASS}${NC} | ${RED}ОШИБОК: ${FAIL}${NC}"
if [[ "$FAIL" -eq 0 ]]; then
    echo -e "  ${GREEN}Все проверки пройдены! Система полностью настроена.${NC}"
else
    failed_list_str="$(printf ', %s' "${FAILED_ITEMS[@]}")"
    failed_list_str="${failed_list_str:2}"
    echo -e "  ${RED}Проваленные пункты: № ${failed_list_str}.${NC}"
    echo -e "  ${RED}Обнаружены замечания. Если вы только что завершили этап, перезагрузите ноутбук (пункт 5 меню).${NC}"
fi
echo -e "${CYAN}======================================================================${NC}"

# статус-файл в ~/.cache — его читает меню install.sh
STATUS_FILE="${USER_HOME}/.cache/fedora_verify_last.status"
run_as_user mkdir -p "${USER_HOME}/.cache" 2>/dev/null || true
TOTAL_CHECKS=$(( PASS + FAIL ))
printf '%s/%s|%s\n' "$PASS" "$TOTAL_CHECKS" "$RUNNING_KVER" > "$STATUS_FILE" 2>/dev/null || true
if [[ -f "$STATUS_FILE" && "$(id -un)" == "root" ]]; then
    chown "$TARGET_USER:$(id -gn "$TARGET_USER" 2>/dev/null || echo "$TARGET_USER")" "$STATUS_FILE" 2>/dev/null || true
fi

echo -e "${CYAN}  Сводка оборудования:${NC}"
if command -v nvidia-smi >/dev/null 2>&1; then
    rtd3_line="$(grep -h "Runtime D3 status:" /proc/driver/nvidia/gpus/*/power 2>/dev/null | head -n 1 | sed 's/^[[:space:]]*//' || true)"
    gpu_line="$(nvidia-smi --query-gpu=name,driver_version --format=csv,noheader 2>/dev/null | head -n 1 || true)"
    if [[ -n "$gpu_line" ]]; then
        echo -e "    • Видеокарта : ${gpu_line}${rtd3_line:+ | $rtd3_line}"
    fi
fi
if command -v zramctl >/dev/null 2>&1; then
    zram_line="$(zramctl --noheadings --output NAME,DISKSIZE,DATA,COMPR 2>/dev/null | head -n 1 | awk '{printf "%s: лимит %s (данные %s -> сжато %s)", $1, $2, $3, $4}' || true)"
    [[ -n "$zram_line" ]] && echo -e "    • Память ZRAM: ${zram_line}"
fi
if grep -q "^linuwu_sense[[:space:]]" <<< "$LSMOD_OUT"; then
    echo -e "    • Контроллер : модуль linuwu_sense активен (DAMX готов к работе)"
fi
echo -e "${CYAN}======================================================================${NC}"