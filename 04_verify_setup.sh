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

ok()   { echo -e "${GREEN}[ OK ]${NC} $1"; ((++PASS)); }
fail() { echo -e "${RED}[FAIL]${NC} $1"; ((++FAIL)); }

TARGET_USER="${SUDO_USER:-$USER}"
USER_HOME="$(getent passwd "$TARGET_USER" 2>/dev/null | cut -d: -f6)"
USER_HOME="${USER_HOME:-$HOME}"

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

echo -e "${CYAN}======================================================================${NC}"
echo -e "${CYAN}  ДИАГНОСТИКА СИСТЕМЫ FEDORA KDE ДЛЯ ACER NITRO V15-51 (16 ПУНКТОВ)   ${NC}"
echo -e "${CYAN}======================================================================${NC}\n"

# 1. DNF5 и RPM Fusion
has_rpmfusion_repo() {
    if dnf repolist --enabled 2>/dev/null | grep -qE 'rpmfusion-free|rpmfusion-nonfree'; then
        return 0
    fi
    ls /etc/yum.repos.d/*rpmfusion*free*.repo /etc/yum.repos.d/*rpmfusion*nonfree*.repo >/dev/null 2>&1
}

if grep -q "^\[main\]" /etc/dnf/dnf.conf 2>/dev/null && \
   grep -q "defaultyes=True" /etc/dnf/dnf.conf 2>/dev/null && \
   grep -q "ip_resolve=4" /etc/dnf/dnf.conf 2>/dev/null && \
   grep -q "max_parallel_downloads=5" /etc/dnf/dnf.conf 2>/dev/null && \
   has_rpmfusion_repo; then
    ok "1. DNF5 настроен ([main], defaultyes, IPv4, 5 потоков) и репозитории RPM Fusion подключены"
else
    fail "1. Настройки DNF5 или репозитории RPM Fusion не активны"
fi

# 2. Btrfs Assistant, Snapper и автоснимки DNF5
snapper_user_ok=0
if [[ -f /etc/snapper/configs/root ]]; then
    allow_users_val="$(awk -F'"' '/^ALLOW_USERS=/{print $2; exit}' /etc/snapper/configs/root 2>/dev/null || true)"
    if [[ -z "$TARGET_USER" || "$TARGET_USER" == "root" ]] || grep -qw "$TARGET_USER" <<< "${allow_users_val//,/ }"; then
        snapper_user_ok=1
    fi
fi

if command -v btrfs-assistant >/dev/null 2>&1 && \
   [[ -f /etc/snapper/configs/root ]] && \
   [[ "$snapper_user_ok" -eq 1 ]] && \
   [[ -f /etc/dnf/libdnf5-plugins/actions.d/snapper.actions ]] && \
   systemctl is-enabled --quiet snapper-cleanup.timer 2>/dev/null; then
    ok "2. Btrfs Assistant, Snapper (root + ALLOW_USERS), таймер очистки и хук DNF5 настроены"
else
    fail "2. Btrfs Assistant, конфиг Snapper, ALLOW_USERS, таймер или хук DNF5 не настроены"
fi

# 3. Графический стек (NVIDIA + intel-media-driver + Vulkan с учётом RTD3)
nvidia_ok=0
if command -v nvidia-smi >/dev/null 2>&1 && lsmod | grep -q "^nvidia"; then
    if __NV_PRIME_RENDER_OFFLOAD=1 nvidia-smi >/dev/null 2>&1 || { sleep 1; __NV_PRIME_RENDER_OFFLOAD=1 nvidia-smi >/dev/null 2>&1; }; then
        nvidia_ok=1
    fi
fi

if [[ "$nvidia_ok" -eq 1 ]] && rpm -q intel-media-driver >/dev/null 2>&1 && rpm -q vulkan-loader >/dev/null 2>&1; then
    ok "3. Графический стек активен (NVIDIA + intel-media-driver + Vulkan)"
else
    fail "3. Драйвер NVIDIA не активен или отсутствуют intel-media-driver / vulkan-loader"
fi

# 4. ZRAM
if swapon --show 2>/dev/null | grep -q "zram"; then
    ok "4. Сжатая память ZRAM активна"
else
    fail "4. ZRAM не активен (проверьте swapon --show)"
fi

# 5. Сетевой планировщик CAKE + BBR и Wi-Fi powersave off
if [[ "$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)" == "bbr" ]] && \
   [[ "$(sysctl -n net.core.default_qdisc 2>/dev/null)" == "cake" ]] && \
   [[ -f /etc/NetworkManager/conf.d/wifi-powersave-off.conf ]]; then
    ok "5. Сеть: CAKE + BBR активны, энергосбережение Wi-Fi отключено"
else
    fail "5. Сетевой стек CAKE + BBR или правило Wi-Fi powersave не применены"
fi

# 6. Ядерные твики памяти и CPU
if [[ "$(sysctl -n vm.swappiness 2>/dev/null)" == "180" ]] && \
   [[ "$(sysctl -n vm.max_map_count 2>/dev/null)" == "2147483642" ]] && \
   [[ "$(sysctl -n vm.vfs_cache_pressure 2>/dev/null)" == "50" ]] && \
   [[ "$(sysctl -n vm.compaction_proactiveness 2>/dev/null)" == "0" ]] && \
   [[ "$(sysctl -n kernel.nmi_watchdog 2>/dev/null)" == "0" ]] && \
   [[ "$(sysctl -n kernel.split_lock_mitigate 2>/dev/null)" == "0" ]]; then
    ok "6. Ядерные твики памяти и CPU (swappiness=180, max_map_count, vfs_cache=50, compaction=0, nmi_watchdog=0, split_lock=0) применены"
else
    fail "6. Ядерные твики sysctl применены не полностью"
fi

# 7. Устройство ntsync и udev
if [[ -f /etc/udev/rules.d/99-gaming-optimizations.rules ]] && \
   grep -q "ntsync" /etc/udev/rules.d/99-gaming-optimizations.rules && \
   [[ -c /dev/ntsync ]]; then
    ok "7. Правила udev (ntsync) применены и устройство /dev/ntsync доступно"
else
    fail "7. Правила udev 99-gaming-optimizations.rules не найдены или устройство /dev/ntsync отсутствует"
fi

# 8. Лимит логов journald
if [[ -f /etc/systemd/journald.conf.d/99-size-limit.conf ]]; then
    ok "8. Лимит размера логов systemd-journald (150 МБ) настроен"
else
    fail "8. Лимит логов journald не применён"
fi

# 9. Кодеки FFmpeg, Bluetooth-аудио и драйвер VA-API NVIDIA
if command -v ffmpeg >/dev/null 2>&1 && rpm -q ffmpeg >/dev/null 2>&1 && \
   rpm -q libva-nvidia-driver libfreeaptx libldac fdk-aac >/dev/null 2>&1; then
    ok "9. Полные кодеки FFmpeg, Bluetooth-кодеки (aptx/ldac/aac) и VA-API NVIDIA установлены"
else
    fail "9. Полный ffmpeg, Bluetooth-кодеки или libva-nvidia-driver установлены не полностью"
fi

# 10. PipeWire
if [[ -f "$USER_HOME/.config/pipewire/pipewire.conf.d/99-gaming-latency.conf" ]] && \
   grep -q "default.clock.rate = 48000" "$USER_HOME/.config/pipewire/pipewire.conf.d/99-gaming-latency.conf" 2>/dev/null; then
    ok "10. Конфигурация PipeWire (48000 Гц) создана"
else
    fail "10. Отсутствует или неверно настроен конфиг PipeWire"
fi

# 11. Игровое окружение, враппер nvgame и базовые утилиты (Git, Kate, ADB)
if command -v steam >/dev/null 2>&1 && rpm -q steam-devices >/dev/null 2>&1 && \
   command -v gamemoderun >/dev/null 2>&1 && [[ -x /usr/local/bin/nvgame ]] && \
   command -v git >/dev/null 2>&1 && command -v kate >/dev/null 2>&1 && command -v adb >/dev/null 2>&1; then
    ok "11. Игровое окружение (Steam, GameMode, nvgame) и утилиты (Git, Kate, ADB) установлены"
else
    fail "11. Steam, GameMode, nvgame или утилиты (Git, Kate, ADB) установлены не полностью"
fi

# 12. Блокировка iTCO_wdt
if grep -q "blacklist iTCO_wdt" /etc/modprobe.d/watchdog.conf 2>/dev/null && \
   grep -q "iTCO_wdt" /proc/cmdline 2>/dev/null && \
   ! lsmod | grep -q "^iTCO_wdt"; then
    ok "12. Аппаратный таймер iTCO_wdt заблокирован (modprobe + GRUB)"
else
    fail "12. Модуль iTCO_wdt не заблокирован в GRUB или всё ещё загружен (проверьте перезагрузку)"
fi

# 13. Профиль Konsole, Fish, Starship и Nano
FONTS_LIST="$(run_as_user fc-list : family 2>/dev/null || true)"
FISH_PROFILE="$USER_HOME/.local/share/konsole/Fish.profile"
if grep -q "DefaultProfile=Fish.profile" "$USER_HOME/.config/konsolerc" 2>/dev/null && \
   [[ -f "$USER_HOME/.local/share/konsole/Newbl1nk.colorscheme" ]] && \
   [[ -f "$FISH_PROFILE" ]] && \
   grep -q "Font=JetBrainsMono Nerd Font,10," "$FISH_PROFILE" 2>/dev/null && \
   grep -qi "JetBrainsMono Nerd Font" <<< "$FONTS_LIST" && \
   command -v fish >/dev/null 2>&1 && command -v starship >/dev/null 2>&1 && \
   [[ -f "$USER_HOME/.nanorc" ]]; then
    ok "13. Терминал: Konsole (Fish + 10pt + Newbl1nk + Nerd Font), Starship и Nano настроены"
else
    fail "13. Настройки Konsole, шрифта Nerd Font (10pt), Fish, Starship или Nano неполные"
fi

# 14. Div Acer Manager Max (DAMX), модуль ядра linuwu_sense и автопересборка на новом ядре
if (command -v DAMX >/dev/null 2>&1 || [[ -x /usr/bin/DAMX ]]) && \
   lsmod | grep -q "^linuwu_sense" && \
   [[ -d /usr/src/linuwu-sense ]] && \
   systemctl is-enabled --quiet linuwu-sense-rebuild.service 2>/dev/null; then
    ok "14. Div Acer Manager Max (DAMX), linuwu_sense и автопересборка на новом ядре активны"
else
    fail "14. DAMX не установлен, linuwu_sense не загружен или не настроена автопересборка"
fi

# 15. Состояние служб systemd
FAILED_UNITS=$(systemctl --failed --no-legend 2>/dev/null | grep -c . || true)
if [[ "$FAILED_UNITS" -eq 0 ]]; then
    ok "15. Упавшие системные службы (systemd failed units) отсутствуют"
else
    fail "15. Обнаружены упавшие службы systemd ($FAILED_UNITS шт.)"
fi

# 16. Локаль (ru_RU интерфейс и время, uk_UA форматы) и часовой пояс Europe/Kyiv
CURRENT_TZ="$(timedatectl show --property=Timezone --value 2>/dev/null || true)"
if [[ "$CURRENT_TZ" == "Europe/Kyiv" ]] && \
   grep -q "^LANG=ru_RU.UTF-8$" /etc/locale.conf 2>/dev/null && \
   grep -q "^LC_MONETARY=uk_UA.UTF-8$" /etc/locale.conf 2>/dev/null && \
   ! grep -q "^LC_TIME=" /etc/locale.conf 2>/dev/null && \
   grep -q "^LANG=ru_RU.UTF-8$" "$USER_HOME/.config/plasma-localerc" 2>/dev/null && \
   grep -q "^LC_MONETARY=uk_UA.UTF-8$" "$USER_HOME/.config/plasma-localerc" 2>/dev/null && \
   ! grep -q "^LC_TIME=" "$USER_HOME/.config/plasma-localerc" 2>/dev/null; then
    ok "16. Локаль (ru_RU интерфейс и время, uk_UA форматы) и часовой пояс Europe/Kyiv настроены"
else
    fail "16. Проверьте часовой пояс (Europe/Kyiv), /etc/locale.conf и ~/.config/plasma-localerc"
fi

echo -e "\n${CYAN}======================================================================${NC}"
echo -e "  ИТОГ ПРОВЕРКИ: ${GREEN}УСПЕШНО: ${PASS}${NC} | ${RED}ОШИБОК: ${FAIL}${NC}"
echo -e "${CYAN}======================================================================${NC}"
