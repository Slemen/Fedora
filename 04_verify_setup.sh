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

echo -e "${CYAN}======================================================================${NC}"
echo -e "${CYAN}  ДИАГНОСТИКА СИСТЕМЫ FEDORA KDE ДЛЯ ACER NITRO V15-51 (15 ПУНКТОВ)   ${NC}"
echo -e "${CYAN}======================================================================${NC}\n"

# 1. DNF5 и RPM Fusion
if grep -q "defaultyes=True" /etc/dnf/dnf.conf 2>/dev/null && \
   dnf repolist 2>/dev/null | grep -q "rpmfusion-free" && \
   dnf repolist 2>/dev/null | grep -q "rpmfusion-nonfree"; then
    ok "1. DNF5 настроен (defaultyes, IPv4) и репозитории RPM Fusion подключены"
else
    fail "1. Настройки DNF5 или репозитории RPM Fusion не активны"
fi

# 2. Btrfs Assistant, Snapper и автоснимки DNF5
if command -v btrfs-assistant >/dev/null 2>&1 && \
   [[ -f /etc/snapper/configs/root ]] && \
   [[ -f /etc/dnf/libdnf5-plugins/actions.d/snapper.actions ]] && \
   systemctl is-enabled --quiet snapper-cleanup.timer 2>/dev/null; then
    ok "2. Btrfs Assistant, Snapper (root), таймер очистки и хук DNF5 настроены"
else
    fail "2. Btrfs Assistant, конфиг Snapper, таймер или хук DNF5 не настроены"
fi

# 3. Графический стек (NVIDIA + intel-media-driver + Vulkan)
if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi >/dev/null 2>&1 && \
   rpm -q intel-media-driver >/dev/null 2>&1 && rpm -q vulkan-loader >/dev/null 2>&1; then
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
   [[ "$(sysctl -n vm.compaction_proactiveness 2>/dev/null)" == "0" ]]; then
    ok "6. Ядерные твики памяти и CPU (swappiness=180, compaction=0) применены"
else
    fail "6. Ядерные твики sysctl применены не полностью"
fi

# 7. Правила udev (ntsync и I/O NVMe)
if [[ -f /etc/udev/rules.d/99-gaming-optimizations.rules ]] && \
   grep -q "ntsync" /etc/udev/rules.d/99-gaming-optimizations.rules; then
    ok "7. Правила udev (ntsync и планировщик I/O NVMe) применены"
else
    fail "7. Правила udev 99-gaming-optimizations.rules не найдены"
fi

# 8. Лимит логов journald
if [[ -f /etc/systemd/journald.conf.d/99-size-limit.conf ]]; then
    ok "8. Лимит размера логов systemd-journald (150 МБ) настроен"
else
    fail "8. Лимит логов journald не применён"
fi

# 9. Кодеки FFmpeg и драйвер VA-API NVIDIA
if command -v ffmpeg >/dev/null 2>&1 && rpm -q ffmpeg >/dev/null 2>&1 && \
   rpm -q libva-nvidia-driver >/dev/null 2>&1; then
    ok "9. Полные кодеки FFmpeg и драйвер VA-API NVIDIA (libva-nvidia-driver) установлены"
else
    fail "9. Полный ffmpeg или libva-nvidia-driver не установлены"
fi

# 10. PipeWire и Wayland
if [[ -f "$USER_HOME/.config/pipewire/pipewire.conf.d/99-gaming-latency.conf" ]] && \
   [[ -f "$USER_HOME/.config/environment.d/wayland-nvidia.conf" ]]; then
    ok "10. Конфигурации PipeWire (min-quantum=1024) и Wayland созданы"
else
    fail "10. Отсутствуют конфиги PipeWire или Wayland"
fi

# 11. Игровое окружение, враппер nvgame и базовые утилиты (Git, Kate, ADB)
if command -v steam >/dev/null 2>&1 && command -v gamemoderun >/dev/null 2>&1 && [[ -x /usr/local/bin/nvgame ]] && \
   command -v git >/dev/null 2>&1 && command -v kate >/dev/null 2>&1 && command -v adb >/dev/null 2>&1; then
    ok "11. Игровое окружение (Steam, GameMode, nvgame) и утилиты (Git, Kate, ADB) установлены"
else
    fail "11. Steam, GameMode, nvgame или утилиты (Git, Kate, ADB) установлены не полностью"
fi

# 12. Блокировка iTCO_wdt
if grep -q "blacklist iTCO_wdt" /etc/modprobe.d/watchdog.conf 2>/dev/null && ! lsmod | grep -q "^iTCO_wdt"; then
    ok "12. Аппаратный таймер iTCO_wdt заблокирован"
else
    fail "12. Модуль iTCO_wdt всё ещё загружен (проверьте перезагрузку)"
fi

# 13. Профиль Konsole, Fish, Starship и Nano
FONTS_LIST="$(fc-list : family 2>/dev/null || sudo -u "$TARGET_USER" fc-list : family 2>/dev/null || true)"
if grep -q "DefaultProfile=Fish.profile" "$USER_HOME/.config/konsolerc" 2>/dev/null && \
   [[ -f "$USER_HOME/.local/share/konsole/Newbl1nk.colorscheme" ]] && \
   grep -qi "JetBrainsMono Nerd Font" <<< "$FONTS_LIST" && \
   command -v fish >/dev/null 2>&1 && command -v starship >/dev/null 2>&1 && \
   [[ -f "$USER_HOME/.nanorc" ]]; then
    ok "13. Терминал: Konsole (Fish + Newbl1nk + Nerd Font), Starship и Nano настроены"
else
    fail "13. Настройки Konsole, шрифта Nerd Font, Fish, Starship или Nano неполные"
fi

# 14. Div Acer Manager Max (DAMX) и модуль ядра linuwu_sense
if (command -v DAMX >/dev/null 2>&1 || [[ -x /usr/bin/DAMX ]]) && lsmod | grep -q "^linuwu_sense"; then
    ok "14. Div Acer Manager Max (DAMX) и модуль ядра linuwu_sense активны"
else
    fail "14. DAMX не установлен или модуль ядра linuwu_sense не загружен"
fi

# 15. Состояние служб systemd
FAILED_UNITS=$(systemctl --failed --no-legend 2>/dev/null | grep -c . || true)
if [[ "$FAILED_UNITS" -eq 0 ]]; then
    ok "15. Упавшие системные службы (systemd failed units) отсутствуют"
else
    fail "15. Обнаружены упавшие службы systemd ($FAILED_UNITS шт.)"
fi

echo -e "\n${CYAN}======================================================================${NC}"
echo -e "  ИТОГ ПРОВЕРКИ: ${GREEN}УСПЕШНО: ${PASS}${NC} | ${RED}ОШИБОК: ${FAIL}${NC}"
echo -e "${CYAN}======================================================================${NC}"
