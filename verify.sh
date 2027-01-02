#!/usr/bin/env bash
set -uo pipefail

# ==============================================================================
# ДИАГНОСТИКА НАСТРОЙКИ FEDORA KDE (ACER NITRO V15-51 — 16 ПУНКТОВ)
# ==============================================================================

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
CYAN='\033[0;36m'
NC='\033[0m'
DIM='\033[2m'

PASS=0
FAIL=0
FAILED_ITEMS=()

ok()   { echo -e "${GREEN}[ OK ]${NC} $1"; ((++PASS)); }
fail() { echo -e "${RED}[FAIL]${NC} $1"; ((++FAIL)); FAILED_ITEMS+=("${2:-?}"); }

resolve_target_user() {
    local candidate="${SUDO_USER:-${USER:-$(id -un)}}"
    if [[ "$candidate" == "root" ]]; then
        local login_user; login_user="$(logname 2>/dev/null || true)"
        [[ -n "$login_user" && "$login_user" != "root" ]] && candidate="$login_user"
    fi
    printf '%s' "$candidate"
}

TARGET_USER="$(resolve_target_user)"
if [[ "$TARGET_USER" == "root" ]] || ! id "$TARGET_USER" >/dev/null 2>&1; then
    echo -e "${RED}Ошибка: запустите диагностику от имени обычного пользователя.${NC}" >&2
    exit 1
fi

USER_HOME="$(getent passwd "$TARGET_USER" 2>/dev/null | cut -d: -f6)"
[[ -z "$USER_HOME" || ! -d "$USER_HOME" ]] && { echo -e "${RED}Ошибка домашней папки!${NC}" >&2; exit 1; }

run_as_user() {
    if [[ "$(id -un)" == "$TARGET_USER" ]]; then "$@"; elif command -v runuser >/dev/null 2>&1; then runuser -u "$TARGET_USER" -- "$@"; else sudo -u "$TARGET_USER" "$@"; fi
}

if [[ $EUID -ne 0 ]]; then
    echo -e "${CYAN}Для полной проверки системных конфигураций требуются права администратора.${NC}"
    sudo -v </dev/tty 2>/dev/null || sudo -v
fi

echo -e "${DIM}──────────────────────────────────────────────────────────────────────────${NC}"
echo -e "${CYAN}  ДИАГНОСТИКА СИСТЕМЫ FEDORA KDE ДЛЯ ACER NITRO V15-51 (16 ПУНКТОВ)   ${NC}"
echo -e "${DIM}──────────────────────────────────────────────────────────────────────────${NC}\n"

# Проверка Secure Boot в начале диагностики
if command -v mokutil >/dev/null 2>&1; then
    if mokutil --sb-state 2>/dev/null | grep -i "enabled" >/dev/null; then
        echo -e "${RED}[!] ВНИМАНИЕ: В BIOS/UEFI включён Secure Boot!${NC}"
        echo -e "${RED}    Модули nvidia и linuwu_sense не загрузятся без MOK-подписи.${NC}"
        echo -e "${RED}    Отключите Secure Boot в настройках BIOS/UEFI ноутбука.${NC}\n"
    fi
fi

RUNNING_KVER="$(uname -r)"
LATEST_KVER="$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-core 2>/dev/null | sort -V | tail -n 1 || true)"
if [[ -n "$LATEST_KVER" && "$LATEST_KVER" != "$RUNNING_KVER" ]]; then
    echo -e "${RED}[!] ВНИМАНИЕ: Система работает на старом ядре (${RUNNING_KVER}), установлено новое (${LATEST_KVER}).${NC}"
    echo -e "${RED}    Перезагрузите ноутбук, иначе проверки NVIDIA, ntsync, iTCO_wdt и DAMX могут дать FAIL.${NC}\n"
fi

LSMOD_OUT="$(lsmod 2>/dev/null || true)"

# 1. DNF5 и RPM Fusion
has_rpmfusion_repo() {
    { dnf5 repolist --enabled 2>/dev/null || dnf repolist --enabled 2>/dev/null || true; } | grep -iE 'rpmfusion-(free|nonfree)' >/dev/null && return 0
    for r in /etc/yum.repos.d/rpmfusion-*.repo /usr/share/dnf5/repos.d/rpmfusion-*.repo; do
        [[ -f "$r" ]] && grep -qE '^[[:space:]]*enabled[[:space:]]*=[[:space:]]*1([[:space:]]|$)' "$r" 2>/dev/null && return 0
    done
    return 1
}

dnf_cfg_dump="$(dnf5 --dump-main-config 2>/dev/null || dnf --dump-main-config 2>/dev/null || true)"
dnf_cfg_ok=0
if [[ -n "$dnf_cfg_dump" ]]; then
    grep -qiE '^[[:space:]]*defaultyes[[:space:]]*=[[:space:]]*(1|true|yes)[[:space:]]*$' <<< "$dnf_cfg_dump" && \
    grep -qiE '^[[:space:]]*ip_resolve[[:space:]]*=[[:space:]]*(4|ipv4)[[:space:]]*$' <<< "$dnf_cfg_dump" && \
    grep -qE '^[[:space:]]*max_parallel_downloads[[:space:]]*=[[:space:]]*5[[:space:]]*$' <<< "$dnf_cfg_dump" && dnf_cfg_ok=1
fi
if [[ "$dnf_cfg_ok" -eq 0 ]] && grep -q "^\[main\]" /etc/dnf/dnf.conf 2>/dev/null && \
   grep -q "defaultyes=True" /etc/dnf/dnf.conf 2>/dev/null && \
   grep -q "ip_resolve=4" /etc/dnf/dnf.conf 2>/dev/null && \
   grep -q "max_parallel_downloads=5" /etc/dnf/dnf.conf 2>/dev/null; then
    dnf_cfg_ok=1
fi
[[ "$dnf_cfg_ok" -eq 1 ]] && has_rpmfusion_repo && ok " 1. DNF5 настроен ([main], defaultyes, IPv4, 5 потоков) и репозитории RPM Fusion подключены" || fail " 1. Настройки DNF5 или репозитории RPM Fusion не активны" "1"

# 2. Btrfs Assistant, Snapper (ALLOW_USERS), автоснимки DNF5 и таймер fstrim
snapper_user_ok=0
snapper_cfg_exists=0
if sudo test -f /etc/snapper/configs/root; then
    snapper_cfg_exists=1
    allow_users_val="$(sudo awk -F'=' '/^[[:space:]]*ALLOW_USERS=/{val=$2; gsub(/"/, "", val); gsub(/^[[:space:]]+|[[:space:]]+$/, "", val); print val; exit}' /etc/snapper/configs/root 2>/dev/null || true)"
    allow_users_arr=()
    IFS=', ' read -ra allow_users_arr <<< "$allow_users_val" || true
    for u in "${allow_users_arr[@]}"; do
        [[ "$u" == "$TARGET_USER" ]] && { snapper_user_ok=1; break; }
    done
fi

snapper_hook_ok=0
if [[ -f /etc/dnf/libdnf5-plugins/actions.d/snapper.actions ]] && \
   [[ -x /usr/local/bin/dnf-snapper-pre && -x /usr/local/bin/dnf-snapper-post ]] && \
   rpm -q libdnf5-plugin-actions >/dev/null 2>&1; then
    snapper_hook_ok=1
fi

ba_ok=0
if command -v btrfs-assistant >/dev/null 2>&1; then
    if [[ -x /usr/lib/btrfs-assistant/btrfs-assistant-helper || -x /usr/libexec/btrfs-assistant/btrfs-assistant-helper ]]; then
        [[ -f /usr/share/dbus-1/system-services/org.btrfsassistant.Helper1.service && \
           -f /usr/share/polkit-1/actions/org.btrfsassistant.policy && \
           -f /usr/lib/systemd/system/btrfs-assistant-helper.service ]] && ba_ok=1
    else
        ba_ok=1
    fi
fi

if [[ "$ba_ok" -eq 1 && "$snapper_cfg_exists" -eq 1 && "$snapper_user_ok" -eq 1 && "$snapper_hook_ok" -eq 1 ]] && \
   systemctl is-enabled --quiet snapper-cleanup.timer 2>/dev/null && \
   systemctl is-enabled --quiet fstrim.timer 2>/dev/null; then
    ok " 2. Btrfs Assistant, Snapper (root + ALLOW_USERS), автоснимки DNF5 и таймеры (snapper + fstrim) настроены"
else
    fail " 2. Btrfs Assistant, Snapper, ALLOW_USERS, хук DNF5 или таймеры (snapper/fstrim) не настроены" "2"
fi

# 3. Графический стек (NVIDIA + RTD3 + Dynamic Boost + Vulkan + nvgame офлоад)
# Читаем состояние сна, RTD3 и Dynamic Boost строго до вызова nvidia-smi / vulkaninfo / glxinfo
rtd3_line="$(grep -h "Runtime D3 status:" /proc/driver/nvidia/gpus/*/power 2>/dev/null | head -n 1 | tr -s '[:space:]' ' ' | sed 's/^ //;s/ $//' || true)"
dyn_boost_line="$(grep -h "Notebook Dynamic Boost:" /proc/driver/nvidia/gpus/*/power 2>/dev/null | head -n 1 || true)"
rtd3_control=""
rtd3_runtime=""
for d in /sys/bus/pci/devices/*; do
    if [[ -f "$d/vendor" && "$(cat "$d/vendor" 2>/dev/null)" == "0x10de" ]] && \
       [[ -f "$d/class" ]] && grep -qE '^0x030(000|200)$' "$d/class" 2>/dev/null; then
        rtd3_control="$(cat "$d/power/control" 2>/dev/null || true)"
        rtd3_runtime="$(cat "$d/power/runtime_status" 2>/dev/null || true)"
        break
    fi
done

missing_3=()
nvidia_ok=0
if grep -qE '^nvidia(_drm|_modeset)?[[:space:]]' <<< "$LSMOD_OUT"; then
    nvidia_ok=1
elif command -v nvidia-smi >/dev/null 2>&1 && (nvidia-smi -L >/dev/null 2>&1 || { sleep 1; nvidia-smi -L >/dev/null 2>&1; }); then
    nvidia_ok=1
fi
[[ "$nvidia_ok" -eq 1 ]] || missing_3+=("модуль nvidia")
for pkg in xorg-x11-drv-nvidia-power xorg-x11-drv-nvidia-cuda xorg-x11-drv-nvidia-libs.i686 intel-media-driver vulkan-loader vulkan-loader.i686 mesa-vulkan-drivers.i686 vulkan-tools mesa-demos; do
    rpm -q "$pkg" >/dev/null 2>&1 || missing_3+=("$pkg")
done

[[ "$rtd3_control" == "auto" ]] || missing_3+=("RTD3 power/control=${rtd3_control:-n/a}")
grep -qi "Enabled (fine-grained)" <<< "$rtd3_line" || missing_3+=("RTD3 fine-grained не активен")
on_ac=0
for ps_dir in /sys/class/power_supply/*; do
    [[ -d "$ps_dir" ]] || continue
    if [[ -f "$ps_dir/type" && "$(cat "$ps_dir/type" 2>/dev/null || true)" == "Mains" ]]; then
        [[ -f "$ps_dir/online" && "$(cat "$ps_dir/online" 2>/dev/null || true)" == "1" ]] && { on_ac=1; break; }
    fi
done
if grep -qiE ':[[:space:]]*Supported([[:space:]]|$)' <<< "$dyn_boost_line"; then
    if [[ $on_ac -eq 1 ]]; then
        systemctl is-active --quiet nvidia-powerd.service 2>/dev/null || missing_3+=("nvidia-powerd не активен")
    else
        systemctl is-enabled --quiet nvidia-powerd.service 2>/dev/null || missing_3+=("nvidia-powerd не включён")
    fi
fi
for svc in nvidia-suspend.service nvidia-hibernate.service nvidia-resume.service; do
    systemctl is-enabled --quiet "$svc" 2>/dev/null || missing_3+=("$svc")
done
if command -v vulkaninfo >/dev/null 2>&1; then
    vulkan_sum="$(run_as_user vulkaninfo --summary 2>/dev/null || run_as_user env -u DISPLAY -u WAYLAND_DISPLAY vulkaninfo --summary 2>/dev/null || true)"
    grep -qi "Intel" <<< "$vulkan_sum" || missing_3+=("Vulkan: нет Intel")
    grep -qi "NVIDIA" <<< "$vulkan_sum" || missing_3+=("Vulkan: нет NVIDIA")
fi
if [[ "$(id -un)" == "$TARGET_USER" && -n "${DISPLAY:-}" && -x /usr/local/bin/nvgame ]] && command -v glxinfo >/dev/null 2>&1; then
    glx_out="$(/usr/local/bin/nvgame glxinfo -B 2>/dev/null || true)"
    if ! grep -qi "NVIDIA Corporation" <<< "$glx_out"; then
        sleep 1.5
        glx_out="$(/usr/local/bin/nvgame glxinfo -B 2>/dev/null || true)"
    fi
    grep -qi "NVIDIA Corporation" <<< "$glx_out" || missing_3+=("nvgame не переключил OpenGL на NVIDIA")
fi

if [[ ${#missing_3[@]} -eq 0 ]]; then
    ok " 3. Графический стек активен (NVIDIA + RTD3 + Dynamic Boost + Vulkan + офлоад nvgame)"
else
    fail " 3. Проблемы графического стека: ${missing_3[*]}" "3"
fi

# 4. ZRAM
swapon --show 2>/dev/null | grep "zram" >/dev/null && ok " 4. Сжатая память ZRAM активна" || fail " 4. ZRAM не активен" "4"

# 5. Сеть CAKE + BBR и Wi-Fi powersave off
missing_5=()
[[ "$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)" == "bbr" ]] || missing_5+=("bbr")
[[ "$(sysctl -n net.core.default_qdisc 2>/dev/null)" == "cake" ]] || missing_5+=("cake")
grep -qE '^[[:space:]]*wifi\.powersave[[:space:]]*=[[:space:]]*2([[:space:]]|$)' /etc/NetworkManager/conf.d/wifi-powersave-off.conf 2>/dev/null || missing_5+=("wifi-powersave-off.conf")
if [[ ${#missing_5[@]} -eq 0 ]]; then
    ok " 5. Сеть: CAKE + BBR активны, энергосбережение Wi-Fi отключено"
else
    fail " 5. Не применены сетевые настройки: ${missing_5[*]}" "5"
fi

# 6. Ядерные твики памяти и CPU (полная проверка всех 6 параметров)
missing_6=()
for pair in \
    "vm.swappiness=180" \
    "vm.max_map_count=2147483642" \
    "vm.vfs_cache_pressure=50" \
    "vm.compaction_proactiveness=0" \
    "kernel.nmi_watchdog=0" \
    "kernel.split_lock_mitigate=0"; do
    p_key="${pair%%=*}"
    p_exp="${pair#*=}"
    p_val="$(sysctl -n "$p_key" 2>/dev/null || echo 'n/a')"
    [[ "$p_val" == "$p_exp" ]] || missing_6+=("${p_key}=${p_val} (ожидалось ${p_exp})")
done
if [[ ${#missing_6[@]} -eq 0 ]]; then
    ok " 6. Ядерные твики памяти и CPU (все 6 параметров sysctl) применены"
else
    fail " 6. Твики sysctl не совпали: ${missing_6[*]}" "6"
fi

# 7. NTSYNC (автозагрузка Fedora / ntsync-autoload и права доступа без root)
ntsync_access_ok=0
if run_as_user test -r /dev/ntsync -a -w /dev/ntsync 2>/dev/null; then
    ntsync_access_ok=1
fi

if [[ -f /usr/lib/modules-load.d/ntsync.conf || -f /etc/modules-load.d/ntsync.conf ]]; then
    if [[ -c /dev/ntsync && "$ntsync_access_ok" -eq 1 ]]; then
        ok " 7. NTSYNC: автозагрузка активна, /dev/ntsync доступен пользователю без root"
    elif [[ -c /dev/ntsync ]]; then
        fail " 7. NTSYNC: /dev/ntsync создан, но у пользователя нет прав записи" "7"
    else
        ok " 7. NTSYNC: автозагрузка настроена, /dev/ntsync появится после перезагрузки"
    fi
else
    fail " 7. NTSYNC: отсутствует modules-load.d/ntsync.conf (пакет ntsync-autoload)" "7"
fi

# 8. Лимит логов journald
[[ -f /etc/systemd/journald.conf.d/99-size-limit.conf ]] && ok " 8. Лимит размера логов systemd-journald (150 МБ) настроен" || fail " 8. Лимит логов journald не применён" "8"

# 9. Кодеки FFmpeg, Bluetooth-аудио и живой VA-API
missing_9=()
for pkg in ffmpeg libfreeaptx libldac fdk-aac gstreamer1-plugins-bad-freeworld gstreamer1-plugins-ugly gstreamer1-plugin-libav; do
    rpm -q "$pkg" >/dev/null 2>&1 || missing_9+=("$pkg")
done
rpm -q libva-nvidia-driver >/dev/null 2>&1 || missing_9+=("libva-nvidia-driver")
if command -v vainfo >/dev/null 2>&1; then
    vainfo_out="$(run_as_user vainfo 2>/dev/null || run_as_user vainfo --display drm 2>/dev/null || true)"
    (grep -qi "Intel iHD" <<< "$vainfo_out" && grep -q "VAEntrypointVLD" <<< "$vainfo_out") \
        || missing_9+=("VA-API Intel iHD не активен")
else
    missing_9+=("vainfo (libva-utils) не установлен")
fi
if [[ ${#missing_9[@]} -eq 0 ]]; then
    ok " 9. Кодеки FFmpeg, Bluetooth-кодеки (aptx/ldac/aac) и живой VA-API (Intel iHD + NVIDIA) работают"
else
    fail " 9. Проблемы с кодеками / VA-API: ${missing_9[*]}" "9"
fi

# 10. PipeWire (живая частота 48000 Гц или системный дефолт Fedora)
pw_ok=0
target_uid="$(id -u "$TARGET_USER" 2>/dev/null || true)"
if [[ -n "$target_uid" && -S "/run/user/${target_uid}/pipewire-0" ]] && command -v pw-metadata >/dev/null 2>&1; then
    pw_meta_out="$(run_as_user env XDG_RUNTIME_DIR="/run/user/${target_uid}" pw-metadata -n settings 2>/dev/null || true)"
    grep -qE "key:'clock\.rate'[[:space:]]+value:'48000'" <<< "$pw_meta_out" && pw_ok=1
fi
if [[ "$pw_ok" -eq 0 ]] && grep -qE "^[[:space:]]*#?[[:space:]]*default\.clock\.rate[[:space:]]*=[[:space:]]*48000" /usr/share/pipewire/pipewire.conf 2>/dev/null; then
    pw_ok=1
fi
if [[ "$pw_ok" -eq 1 ]]; then
    ok "10. PipeWire работает на частоте 48000 Гц"
else
    fail "10. PipeWire не работает на частоте 48000 Гц" "10"
fi

# 11. Игровой стек (Steam + Intel iGPU, nvgame 10G)
missing_11=()
for b in steam git kate adb gh; do
    command -v "$b" >/dev/null 2>&1 || missing_11+=("$b")
done
for pkg in hunspell-ru; do
    rpm -q "$pkg" >/dev/null 2>&1 || missing_11+=("$pkg")
done
if command -v flatpak >/dev/null 2>&1; then
    flatpak remotes --columns=name 2>/dev/null | grep -x "flathub" >/dev/null || missing_11+=("flatpak: нет flathub")
fi
[[ -x /usr/local/bin/nvgame ]] || missing_11+=("/usr/local/bin/nvgame")
if [[ -x /usr/local/bin/nvgame ]]; then
    bash -n /usr/local/bin/nvgame >/dev/null 2>&1 || missing_11+=("nvgame: синтаксическая ошибка")
    grep -q "GLCache-nvgame" /usr/local/bin/nvgame 2>/dev/null || missing_11+=("nvgame: нет GLCache-nvgame")
    grep -q 'MESA_SHADER_CACHE_MAX_SIZE=10G' /usr/local/bin/nvgame 2>/dev/null \
        || missing_11+=("nvgame: MESA_SHADER_CACHE_MAX_SIZE")
    grep -q 'EUID -eq 0' /usr/local/bin/nvgame 2>/dev/null \
        || missing_11+=("nvgame: нет защиты от root")
    grep -q 'USE_PCORES' /usr/local/bin/nvgame 2>/dev/null \
        || missing_11+=("nvgame: нет поддержки -p (P-cores)")
    grep -q 'FPS_LIMIT' /usr/local/bin/nvgame 2>/dev/null \
        || missing_11+=("nvgame: нет поддержки -f (FPS limiter)")
    grep -q 'systemd-inhibit' /usr/local/bin/nvgame 2>/dev/null \
        || missing_11+=("nvgame: нет systemd-inhibit (сон не блокируется)")
fi

grep -q "PrefersNonDefaultGPU=false" "$USER_HOME/.local/share/applications/steam.desktop" 2>/dev/null \
    || missing_11+=("steam.desktop: нет PrefersNonDefaultGPU=false")
if [[ ${#missing_11[@]} -eq 0 ]]; then
    ok "11. Игровой стек активен (Steam + Intel iGPU, nvgame 10G)"
else
    fail "11. Не найдены/не настроены компоненты игр: ${missing_11[*]}" "11"
fi

# 12. Блокировка iTCO_wdt и сохранность blacklist nouveau/nova_core во всех ядрах GRUB
grubby_all_out="$(sudo grubby --info=ALL 2>/dev/null || true)"
grubby_default_out="$(sudo grubby --info=DEFAULT 2>/dev/null || true)"
if grep -qE '^[[:space:]]*blacklist[[:space:]]+iTCO_wdt([[:space:]]|$)' /etc/modprobe.d/watchdog.conf 2>/dev/null && \
   grep -qE '^[[:space:]]*install[[:space:]]+iTCO_wdt[[:space:]]+/bin/true([[:space:]]|$)' /etc/modprobe.d/watchdog.conf 2>/dev/null && \
   ! grep -q "^iTCO_wdt[[:space:]]" <<< "$LSMOD_OUT" && \
   [[ -n "$grubby_all_out" ]] && ! grep -q "iTCO_wdt" <<< "$grubby_all_out" && \
   [[ -n "$grubby_default_out" ]] && grep -q "modprobe.blacklist=nouveau" <<< "$grubby_default_out" && \
   grep -qE '(^|[[:space:]])modprobe\.blacklist=[^[:space:]]*nouveau' /proc/cmdline 2>/dev/null; then
    ok "12. Таймер iTCO_wdt заблокирован (modprobe.d + выгружен), во всех ядрах GRUB чисто и blacklist nouveau цел"
else
    fail "12. Модуль iTCO_wdt не заблокирован, остался в grubby или повреждён modprobe.blacklist=nouveau" "12"
fi

# 13. Терминал Konsole, Fish (синтаксис + дефолтный шелл), Starship и Nano
FONTS_LIST="$(run_as_user fc-list : family 2>/dev/null || true)"
FISH_PROFILE="$USER_HOME/.local/share/konsole/Fish.profile"
missing_13=()
grep -q "DefaultProfile=Fish.profile" "$USER_HOME/.config/konsolerc" 2>/dev/null || missing_13+=("DefaultProfile=Fish.profile в konsolerc")
[[ -f "$USER_HOME/.local/share/konsole/Newbl1nk.colorscheme" ]] || missing_13+=("Newbl1nk.colorscheme")
[[ -f "$FISH_PROFILE" ]] || missing_13+=("Fish.profile")
grep -qE "^Font=JetBrainsMono Nerd Font,[0-9]+," "$FISH_PROFILE" 2>/dev/null || missing_13+=("шрифт в Fish.profile")
grep -qi "JetBrainsMono Nerd Font" <<< "$FONTS_LIST" || missing_13+=("шрифт JetBrainsMono Nerd Font")
command -v fish >/dev/null 2>&1 || missing_13+=("fish")
[[ -f "$USER_HOME/.config/fish/config.fish" ]] || missing_13+=("config.fish")
if [[ -f "$USER_HOME/.config/fish/config.fish" ]] && command -v fish >/dev/null 2>&1; then
    run_as_user fish -n "$USER_HOME/.config/fish/config.fish" >/dev/null 2>&1 || missing_13+=("синтаксис config.fish")
fi
[[ "$(getent passwd "$TARGET_USER" 2>/dev/null | cut -d: -f7)" == "/usr/bin/fish" ]] || missing_13+=("шелл пользователя != /usr/bin/fish")
command -v starship >/dev/null 2>&1 || missing_13+=("starship")
[[ -f "$USER_HOME/.config/starship.toml" ]] || missing_13+=("starship.toml")
[[ -f "$USER_HOME/.nanorc" ]] || missing_13+=("~/.nanorc")
sudo test -f /root/.nanorc 2>/dev/null || missing_13+=("/root/.nanorc")

if [[ ${#missing_13[@]} -eq 0 ]]; then
    ok "13. Терминал: Konsole, Fish (синтаксис + дефолтный шелл), Starship и Nano настроены"
else
    fail "13. Не хватает/не настроено: ${missing_13[*]}" "13"
fi

# 14. DAMX, демон, sysfs и linuwu_sense
missing_14=()
(command -v DAMX >/dev/null 2>&1 || [[ -x /usr/bin/DAMX ]]) || missing_14+=("DAMX")
grep -q "^linuwu_sense[[:space:]]" <<< "$LSMOD_OUT" || missing_14+=("модуль linuwu_sense")
[[ -d /usr/src/linuwu-sense ]] || missing_14+=("/usr/src/linuwu-sense")
systemctl is-enabled --quiet linuwu-sense-rebuild.service 2>/dev/null || missing_14+=("linuwu-sense-rebuild.service")
systemctl is-active --quiet damx-daemon.service 2>/dev/null || missing_14+=("damx-daemon.service не активен")
[[ -d /sys/devices/platform/acer-wmi/nitro_sense ]] || missing_14+=("sysfs nitro_sense")

if [[ ${#missing_14[@]} -eq 0 ]]; then
    ok "14. Div Acer Manager Max (DAMX + демон + sysfs), linuwu_sense и автопересборка на новом ядре активны"
else
    fail "14. Проблемы DAMX: ${missing_14[*]}" "14"
fi

# 15. Службы systemd
if ! failed_out="$(systemctl --failed --no-legend 2>/dev/null)"; then
    fail "15. Не удалось получить список упавших служб systemd" "15"
elif [[ -z "$failed_out" ]]; then
    ok "15. Упавшие системные службы systemd отсутствуют"
else
    FAILED_UNITS="$(grep -c . <<< "$failed_out")"
    fail "15. Обнаружены упавшие службы systemd ($FAILED_UNITS шт.)" "15"
fi

# 16. Локаль и часовой пояс Europe/Kyiv
CURRENT_TZ="$(timedatectl show --property=Timezone --value 2>/dev/null || true)"
missing_16=()
[[ "$CURRENT_TZ" == "Europe/Kyiv" ]] || missing_16+=("TZ=${CURRENT_TZ:-n/a} (ожидалось Europe/Kyiv)")
grep -qiE '^LANG="?ru_RU\.utf-?8"?$' /etc/locale.conf 2>/dev/null || missing_16+=("LANG в /etc/locale.conf")
grep -qiE '^LC_MONETARY="?uk_UA\.utf-?8"?$' /etc/locale.conf 2>/dev/null || missing_16+=("LC_MONETARY в /etc/locale.conf")
(! grep -q "^LC_TIME=" /etc/locale.conf 2>/dev/null || grep -qiE '^LC_TIME="?ru_RU\.utf-?8"?$' /etc/locale.conf 2>/dev/null) || missing_16+=("LC_TIME в /etc/locale.conf")
grep -qiE '^LANG="?ru_RU\.utf-?8"?$' "$USER_HOME/.config/plasma-localerc" 2>/dev/null || missing_16+=("LANG в plasma-localerc")
grep -qiE '^LC_MONETARY="?uk_UA\.utf-?8"?$' "$USER_HOME/.config/plasma-localerc" 2>/dev/null || missing_16+=("LC_MONETARY в plasma-localerc")
(! grep -q "^LC_TIME=" "$USER_HOME/.config/plasma-localerc" 2>/dev/null || grep -qiE '^LC_TIME="?ru_RU\.utf-?8"?$' "$USER_HOME/.config/plasma-localerc" 2>/dev/null) || missing_16+=("LC_TIME в plasma-localerc")

if [[ ${#missing_16[@]} -eq 0 ]]; then
    ok "16. Локаль (ru_RU интерфейс и время, uk_UA форматы) и часовой пояс Europe/Kyiv настроены"
else
    fail "16. Проблемы локали/времени: ${missing_16[*]}" "16"
fi

echo -e "\n${DIM}──────────────────────────────────────────────────────────────────────────${NC}"
echo -e "  ИТОГ ПРОВЕРКИ: ${GREEN}УСПЕШНО: ${PASS}${NC} | ${RED}ОШИБОК: ${FAIL}${NC}"
if [[ "$FAIL" -eq 0 ]]; then
    echo -e "  ${GREEN}Все проверки пройдены! Система полностью настроена.${NC}"
else
    failed_list_str="$(printf ', %s' "${FAILED_ITEMS[@]}")"
    echo -e "  ${RED}Проваленные пункты: № ${failed_list_str:2}.${NC}"
fi
echo -e "${DIM}──────────────────────────────────────────────────────────────────────────${NC}"

STATUS_FILE="${USER_HOME}/.cache/fedora_verify_last.status"
run_as_user mkdir -p "${USER_HOME}/.cache" 2>/dev/null || true
printf '%s/%s|%s\n' "$PASS" "$(( PASS + FAIL ))" "$RUNNING_KVER" > "$STATUS_FILE" 2>/dev/null || true
if [[ -f "$STATUS_FILE" && "$(id -un)" == "root" ]]; then
    chown "$TARGET_USER:$(id -gn "$TARGET_USER")" "$STATUS_FILE" 2>/dev/null || true
fi

echo -e "${CYAN}  Сводка оборудования и режимов:${NC}"
root_fstype="$(findmnt -no FSTYPE / 2>/dev/null || echo 'n/a')"
root_free="$(df -P -h / 2>/dev/null | awk 'NR==2 {print $4}' || echo 'н/д')"
fstrim_state="отключён"
systemctl is-enabled --quiet fstrim.timer 2>/dev/null && fstrim_state="активен"
echo -e "    • Система/ФС : Ядро ${RUNNING_KVER} | ${root_fstype} (свободно ${root_free}, fstrim.timer: ${fstrim_state})"

nvme_model="$(lsblk -d -n -o NAME,MODEL 2>/dev/null | awk '/^nvme/ {$1=""; sub(/^[[:space:]]+/, ""); print; exit}' || true)"
nvme_temp=""
for h in /sys/class/hwmon/hwmon*; do
    if [[ -f "$h/name" ]] && grep -qi "nvme" "$h/name" 2>/dev/null; then
        if [[ -f "$h/temp1_input" ]]; then
            t_raw="$(cat "$h/temp1_input" 2>/dev/null || echo 0)"
            [[ "$t_raw" -gt 0 ]] && nvme_temp="$(( t_raw / 1000 ))°C"
            break
        fi
    fi
done
echo -e "    • Накопитель : ${nvme_model:-NVMe SSD}${nvme_temp:+ | Температура: +${nvme_temp}}"

if command -v nvidia-smi >/dev/null 2>&1; then
    gpu_line="$(nvidia-smi --query-gpu=name,driver_version --format=csv,noheader 2>/dev/null | head -n 1 || true)"
    rtd3_info="${rtd3_line}"
    [[ -n "$rtd3_runtime" ]] && rtd3_info="${rtd3_info:+${rtd3_info} }[${rtd3_runtime}]"
    [[ -n "$gpu_line" ]] && echo -e "    • Видеокарта : ${gpu_line}${rtd3_info:+ | $rtd3_info}"
fi

if command -v zramctl >/dev/null 2>&1; then
    zram_line="$(zramctl --noheadings --output NAME,DISKSIZE,DATA,COMPR 2>/dev/null | head -n 1 | awk '{printf "%s: лимит %s (данные %s -> сжато %s)", $1, $2, $3, $4}' || true)"
    [[ -n "$zram_line" ]] && echo -e "    • Память ZRAM: ${zram_line}"
fi

if command -v iw >/dev/null 2>&1; then
    wifi_dev="$(iw dev 2>/dev/null | awk '$1=="Interface" {print $2; exit}' || true)"
    if [[ -n "$wifi_dev" ]]; then
        ps_raw="$(iw dev "$wifi_dev" get power_save 2>/dev/null || true)"
        if grep -qi "off" <<< "$ps_raw"; then
            echo -e "    • Сеть Wi-Fi : ${wifi_dev} | Энергосбережение: отключено (off)"
        elif grep -qi "on" <<< "$ps_raw"; then
            echo -e "    • Сеть Wi-Fi : ${wifi_dev} | Энергосбережение: ${YELLOW}ВКЛЮЧЕНО (powersave on)${NC}"
        else
            echo -e "    • Сеть Wi-Fi : ${wifi_dev}"
        fi
    fi
fi

if command -v tuned-adm >/dev/null 2>&1; then
    pp_mode="$(tuned-adm active 2>/dev/null | awk -F': ' '/Current active profile:/{print $2}' || true)"
    [[ -n "$pp_mode" ]] && echo -e "    • Питание ОС : профиль ${pp_mode}"
fi

if command -v mokutil >/dev/null 2>&1; then
    if mokutil --sb-state 2>/dev/null | grep -i "enabled" >/dev/null; then
        echo -e "    • Безопасность: Secure Boot ${RED}ВКЛЮЧЁН [!]${NC}"
    else
        echo -e "    • Безопасность: Secure Boot отключён (OK)"
    fi
fi

if grep -q "^linuwu_sense[[:space:]]" <<< "$LSMOD_OUT"; then
    reb_state="отключена"
    if systemctl is-enabled --quiet linuwu-sense-rebuild.service 2>/dev/null; then
        reb_res="$(systemctl show -p Result --value linuwu-sense-rebuild.service 2>/dev/null || echo success)"
        [[ "$reb_res" == "success" ]] && reb_res="OK"
        reb_state="автопересборка: ${reb_res}"
    fi
    echo -e "    • Контроллер : модуль linuwu_sense активен (DAMX готов к работе, ${reb_state})"
fi
echo -e "${DIM}──────────────────────────────────────────────────────────────────────────${NC}"

[[ $FAIL -eq 0 ]]
