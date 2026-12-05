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
SUDO_PID=""
PARENT_PID=$$
TARGET_USER="${SUDO_USER:-$USER}"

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

if [[ $EUID -eq 0 ]]; then
    echo -e "${RED}Ошибка: не запускайте скрипт от имени root (без sudo).${NC}" >&2
    exit 1
fi

if pgrep -x "dnf" >/dev/null 2>&1 || pgrep -x "dnf5" >/dev/null 2>&1; then
    echo -e "${RED}Ошибка: пакетный менеджер DNF сейчас занят другим процессом. Дождитесь завершения и повторите.${NC}" >&2
    exit 1
fi

sudo -v
( while kill -0 "$PARENT_PID" 2>/dev/null; do sleep 50; sudo -n true 2>/dev/null || exit 0; done ) >/dev/null 2>&1 &
SUDO_PID=$!

echo -e "${CYAN}======================================================================${NC}"
echo -e "${CYAN}  ЭТАП 1: БАЗОВАЯ НАСТРОЙКА, NVIDIA И ТВИКИ (ACER NITRO V15-51)       ${NC}"
echo -e "${CYAN}======================================================================${NC}"

STEP="настройка DNF5"
echo -e "\n${YELLOW}[1/8] Настройка пакетного менеджера DNF5 (defaultyes, IPv4)...${NC}"
DNF_CONF="/etc/dnf/dnf.conf"
sudo touch "$DNF_CONF"
for param in "defaultyes=True" "ip_resolve=4"; do
    key="${param%%=*}"
    if grep -qE "^${key}=" "$DNF_CONF"; then
        sudo sed -i "s|^${key}=.*|${param}|" "$DNF_CONF"
    else
        echo "$param" | sudo tee -a "$DNF_CONF" > /dev/null
    fi
done

STEP="подключение репозиториев RPM Fusion"
echo -e "\n${YELLOW}[2/8] Подключение репозиториев RPM Fusion (Free и Nonfree)...${NC}"
FEDORA_VER=$(rpm -E %fedora)
sudo dnf install -y \
    "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${FEDORA_VER}.noarch.rpm" \
    "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${FEDORA_VER}.noarch.rpm"
sudo dnf config-manager setopt fedora-cisco-openh264.enabled=1 || true

STEP="обновление системы и настройка Btrfs Assistant + Snapper"
echo -e "\n${YELLOW}[3/8] Обновление системы и настройка автоснимков Btrfs (Snapper + DNF5)...${NC}"
sudo dnf upgrade -y --refresh
sudo systemctl daemon-reload
sudo dnf install -y btrfs-assistant snapper libdnf5-plugin-actions

if [[ ! -f /etc/snapper/configs/root ]]; then
    sudo snapper -c root create-config /
fi
sudo snapper -c root set-config ALLOW_USERS="$TARGET_USER" SYNC_ACL=yes TIMELINE_CREATE="no" NUMBER_LIMIT="10" NUMBER_LIMIT_IMPORTANT="5"
sudo systemctl enable --now snapper-cleanup.timer

sudo mkdir -p /etc/dnf/libdnf5-plugins/actions.d
sudo tee /etc/dnf/libdnf5-plugins/actions.d/snapper.actions > /dev/null << 'EOF'
pre_transaction::::/usr/bin/sh -c echo\ "tmp.cmd=$(ps\ -o\ command\ --no-headers\ -p\ '${pid}')"
pre_transaction::::/usr/bin/sh -c echo\ "tmp.snapper_pre_number=$(snapper\ -c\ root\ create\ -t\ pre\ -c\ number\ -p\ -d\ '${tmp.cmd}')"
post_transaction::::/usr/bin/sh -c if\ [\ -n\ "${tmp.snapper_pre_number}"\ ];\ then\ snapper\ -c\ root\ create\ -t\ post\ --pre-number\ "${tmp.snapper_pre_number}"\ -c\ number\ -d\ "${tmp.cmd}";\ fi
EOF

STEP="установка графического стека NVIDIA, Vulkan и Intel Media Driver"
echo -e "\n${YELLOW}[4/8] Установка драйвера NVIDIA, CUDA, Vulkan и intel-media-driver...${NC}"
sudo dnf install -y akmod-nvidia xorg-x11-drv-nvidia-cuda vulkan-loader intel-media-driver

STEP="применение ядерных твиков sysctl, CAKE + BBR и отключение энергосбережения Wi-Fi"
echo -e "\n${YELLOW}[5/8] Применение ядерных твиков sysctl (CAKE + BBR) и Wi-Fi powersave off...${NC}"
sudo tee /etc/modules-load.d/network-tuning.conf > /dev/null << 'EOF'
tcp_bbr
sch_cake
EOF
sudo modprobe tcp_bbr
sudo modprobe sch_cake

sudo rm -f /etc/sysctl.d/99-cachyos-tweaks.conf
sudo tee /etc/sysctl.d/99-nitro-tweaks.conf > /dev/null << 'EOF'
# Оптимизация работы со сжатой памятью ZRAM и кэшем ФС
vm.swappiness = 180
vm.vfs_cache_pressure = 50
vm.compaction_proactiveness = 0

# Снижение накладных расходов CPU
kernel.nmi_watchdog = 0

# Сетевой стек CAKE + BBR для минимального джиттера в онлайн-играх
net.core.default_qdisc = cake
net.ipv4.tcp_congestion_control = bbr
EOF
sudo sysctl --system

# Отключение энергосбережения Wi-Fi для стабильного пинга
sudo mkdir -p /etc/NetworkManager/conf.d
sudo tee /etc/NetworkManager/conf.d/wifi-powersave-off.conf > /dev/null << 'EOF'
[connection]
wifi.powersave = 2
EOF
sudo systemctl restart NetworkManager

STEP="применение игровых правил udev (ntsync и планировщик I/O NVMe)"
echo -e "\n${YELLOW}[6/8] Применение правил udev для ntsync и I/O NVMe...${NC}"
sudo tee /etc/udev/rules.d/99-gaming-optimizations.rules > /dev/null << 'EOF'
# Доступ пользователя к драйверу синхронизации ntsync для Wine/Proton
KERNEL=="ntsync", MODE="0660", TAG+="uaccess"

# Минимальная задержка ввода-вывода для NVMe SSD
ACTION=="add|change", KERNEL=="nvme[0-9]*", ATTR{queue/scheduler}="none"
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

CURRENT_KARGS=$(sudo grubby --info=DEFAULT | awk -F= '/^args=/{print $2}')
if [[ "$CURRENT_KARGS" != *"iTCO_wdt"* ]]; then
    sudo grubby --update-kernel=ALL --args="modprobe.blacklist=iTCO_wdt,iTCO_vendor_support"
fi

FINISHED=1
echo -e "\n${GREEN}======================================================================${NC}"
echo -e "${GREEN}  ЭТАП 1 ЗАВЕРШЁН! Подождите 2-3 минуты сборки модуля NVIDIA и         ${NC}"
echo -e "${GREEN}  обязательно ПЕРЕЗАГРУЗИТЕ ноутбук перед запуском Этапа 2.           ${NC}"
echo -e "${GREEN}======================================================================${NC}"
