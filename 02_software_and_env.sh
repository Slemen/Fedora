#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# ЭТАП 2: МУЛЬТИМЕДИА, STEAM, GAMEMODE, MANGOHUD, NVGAME, УТИЛИТЫ И ТЕРМИНАЛ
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
TMP_TAR=""
TMP_ZIP=""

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
    [[ -n "$TMP_TAR" ]] && rm -f "$TMP_TAR"
    [[ -n "$TMP_ZIP" ]] && rm -f "$TMP_ZIP"
    if [[ -n "$SUDO_PID" ]]; then
        pkill -P "$SUDO_PID" 2>/dev/null || true
        kill "$SUDO_PID" 2>/dev/null || true
    fi
    if [[ $FINISHED -eq 0 && $rc -ne 0 ]]; then
        echo -e "\n${RED}[ОШИБКА] Скрипт остановлен на шаге: ${STEP}. Исправьте причину выше и запустите снова.${NC}" >&2
    fi
}
trap on_exit EXIT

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

TARGET_USER="$(resolve_target_user)"
if [[ "$TARGET_USER" == "root" ]] || ! id "$TARGET_USER" >/dev/null 2>&1; then
    echo -e "${RED}Ошибка: не запускайте скрипт от имени root или без корректного обычного пользователя.${NC}" >&2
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

# Однократная резервная копия существующего файла перед перезаписью (*.pre-nitro.bak).
# Копия создаётся только один раз, поэтому повторный запуск не затирает оригинал.
backup_user_file() {
    local f="$1"
    if [[ -f "$f" && ! -e "${f}.pre-nitro.bak" ]]; then
        run_as_user cp -p "$f" "${f}.pre-nitro.bak" 2>/dev/null || true
        echo -e "${CYAN}[i] Резервная копия: ${f}.pre-nitro.bak${NC}"
    fi
}

backup_root_file() {
    local f="$1"
    if sudo test -f "$f" && ! sudo test -e "${f}.pre-nitro.bak"; then
        sudo cp -p "$f" "${f}.pre-nitro.bak" 2>/dev/null || true
        echo -e "${CYAN}[i] Резервная копия: ${f}.pre-nitro.bak${NC}"
    fi
}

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

# [FIX] проверяем, что RPM Fusion подключён (Этап 1 выполнен), иначе gstreamer1-plugins-bad-freeworld не установится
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

if ! has_rpmfusion_repo; then
    echo -e "${RED}Ошибка: репозитории RPM Fusion не подключены. Сначала выполните Этап 1 (01_base_and_nvidia.sh).${NC}" >&2
    exit 1
fi

wait_for_dnf_lock

sudo -v
( while kill -0 "$PARENT_PID" 2>/dev/null; do sleep 50; sudo -n true 2>/dev/null || exit 0; done ) </dev/null >/dev/null 2>&1 &
SUDO_PID=$!

echo -e "${CYAN}======================================================================${NC}"
echo -e "${CYAN}  ЭТАП 2: КОДЕКИ, STEAM, GAMEMODE, NVGAME И ТЕРМИНАЛ (NITRO V15-51)   ${NC}"
echo -e "${CYAN}======================================================================${NC}"

STEP="установка мультимедиа-кодеков и драйвера VA-API"
STEP_TS=$SECONDS
echo -e "\n${YELLOW}[1/5] Установка полных кодеков FFmpeg, GStreamer и libva-nvidia-driver...${NC}"
if rpm -q ffmpeg >/dev/null 2>&1; then
    echo -e "${CYAN}[i] Полный ffmpeg уже установлен.${NC}"
elif rpm -q ffmpeg-free >/dev/null 2>&1; then
    # [FIX] allow_vendor_change=1 — иначе в Fedora 45 DNF5 откажется менять вендора
    sudo dnf swap -y --setopt=allow_vendor_change=1 ffmpeg-free ffmpeg --allowerasing
else
    sudo dnf install -y ffmpeg
fi
sudo dnf install -y --setopt=allow_vendor_change=1 gstreamer1-plugins-bad-freeworld gstreamer1-plugins-ugly gstreamer1-plugin-libav libfreeaptx libldac fdk-aac
sudo dnf install -y libva-nvidia-driver 2>/dev/null || \
    sudo dnf install -y nvidia-vaapi-driver 2>/dev/null || \
    echo -e "${YELLOW}[!] VA-API драйвер NVIDIA не найден в репозиториях, пропускаем.${NC}"
echo -e "${GREEN}✔ Кодеки FFmpeg, GStreamer и VA-API установлены за $(format_duration $(( SECONDS - STEP_TS ))).${NC}"

STEP="установка Steam, GameMode, MangoHud, утилит и словаря"
STEP_TS=$SECONDS
echo -e "\n${YELLOW}[2/5] Установка Steam, GameMode, MangoHud, Fish, Kate, ADB и Hunspell-RU...${NC}"
sudo dnf install -y steam gamemode mangohud fish kate android-tools hunspell-ru unzip
for pkg32 in gamemode.i686 mangohud.i686; do
    sudo dnf install -y "$pkg32" 2>/dev/null || echo -e "${CYAN}[i] ${pkg32} недоступен в репозиториях — 32-битная поддержка ${pkg32%.i686} не критична для большинства игр.${NC}"
done
if ! sudo dnf install -y nano-default-editor 2>/dev/null; then
    if sudo dnf install -y nano 2>/dev/null; then
        echo -e "${CYAN}[i] nano-default-editor не установлен (возможен конфликт с другим редактором), но nano доступен.${NC}"
    else
        echo -e "${YELLOW}[!] Не удалось установить nano — проверьте вручную.${NC}"
    fi
fi
# [FIX] проверяем наличие группы gamemode, чтобы usermod не упал
if getent group gamemode >/dev/null 2>&1; then
    sudo usermod -aG gamemode "$TARGET_USER"
else
    echo -e "${YELLOW}[!] Группа gamemode не найдена (пакет gamemode не установлен?) — пропускаем добавление пользователя.${NC}"
fi

STEAM_DESKTOP="$USER_HOME/.local/share/applications/steam.desktop"
if [[ ! -f "$STEAM_DESKTOP" ]]; then
    run_as_user mkdir -p "$USER_HOME/.local/share/applications"
    run_as_user tee "$STEAM_DESKTOP" > /dev/null << 'EOF'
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
    target_uid="$(id -u "$TARGET_USER" 2>/dev/null || true)"
    if [[ -n "$target_uid" && -S "/run/user/${target_uid}/bus" ]]; then
        run_as_user env XDG_RUNTIME_DIR="/run/user/${target_uid}" \
            DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${target_uid}/bus" \
            kbuildsycoca6 >/dev/null 2>&1 || true
    else
        run_as_user kbuildsycoca6 >/dev/null 2>&1 || true
    fi
    echo -e "${CYAN}[i] Создан пользовательский ярлык Steam (без PrefersNonDefaultGPU=true).${NC}"
fi

DOCS_BASE="$USER_HOME/Документы"
[[ -d "$DOCS_BASE" ]] || DOCS_BASE="$USER_HOME/Documents"
REPO_TARGET="$DOCS_BASE/Fedora"
if [[ ! -d "$REPO_TARGET" && ! -d "$USER_HOME/Fedora" ]]; then
    run_as_user mkdir -p "$DOCS_BASE"
    run_as_user env GIT_TERMINAL_PROMPT=0 timeout 30 git clone https://github.com/Slemen/Fedora.git "$REPO_TARGET" >/dev/null 2>&1 || true
fi
echo -e "${GREEN}✔ Steam, GameMode, MangoHud и утилиты установлены за $(format_duration $(( SECONDS - STEP_TS ))).${NC}"

STEP="настройка звука PipeWire, MangoHud и враппера nvgame"
echo -e "\n${YELLOW}[3/5] Настройка PipeWire, исключения Steam в Baloo, MangoHud и nvgame...${NC}"
run_as_user mkdir -p "$USER_HOME/.config/pipewire/pipewire.conf.d" "$USER_HOME/.config/MangoHud" "$USER_HOME/.local/share/Steam" "$USER_HOME/.cache/nvidia/GLCache" "$USER_HOME/.cache/dxvk"

if command -v flatpak >/dev/null 2>&1; then
    sudo flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
fi

backup_user_file "$USER_HOME/.config/pipewire/pipewire.conf.d/99-gaming-latency.conf"
run_as_user tee "$USER_HOME/.config/pipewire/pipewire.conf.d/99-gaming-latency.conf" > /dev/null << 'EOF'
context.properties = {
    default.clock.rate = 48000
}
EOF

if command -v balooctl6 >/dev/null 2>&1; then
    baloo_rc="$USER_HOME/.config/baloofilerc"
    steam_exclude_entry="${USER_HOME}/.local/share/Steam/"
    steam_exclude_line="exclude folders[\$e]=${steam_exclude_entry}"
    if [[ ! -s "$baloo_rc" ]]; then
        printf '[General]\ndbVersion=2\n%s\n' "$steam_exclude_line" | run_as_user tee "$baloo_rc" >/dev/null
    else
        run_as_user python3 - "$baloo_rc" "$steam_exclude_entry" "$steam_exclude_line" << 'PY'
import sys, pathlib

p = pathlib.Path(sys.argv[1])
steam_dir = sys.argv[2]
default_line = sys.argv[3]

lines = p.read_text(encoding="utf-8", errors="replace").splitlines()
replaced = False
out = []

for line in lines:
    if line.startswith("exclude folders"):
        key, sep, raw_val = line.partition("=")
        if not sep:
            out.append(line)
            continue
        existing = [item.strip() for item in raw_val.split(",") if item.strip()]
        normalized = {item.rstrip("/") for item in existing}
        if steam_dir.rstrip("/") not in normalized:
            existing.append(steam_dir)
        out.append(f"{key}={','.join(existing)}")
        replaced = True
    else:
        out.append(line)

if not replaced:
    inserted = False
    new_out = []
    for line in out:
        new_out.append(line)
        if not inserted and line.strip() == "[General]":
            new_out.append(default_line)
            inserted = True
    if not inserted:
        if new_out and new_out[-1] != "":
            new_out.append("")
        new_out.extend(["[General]", default_line])
    out = new_out

p.write_text("\n".join(out) + "\n", encoding="utf-8")
PY
    fi
    target_uid="$(id -u "$TARGET_USER" 2>/dev/null || true)"
    if [[ -n "$target_uid" && -S "/run/user/${target_uid}/bus" ]]; then
        run_as_user env XDG_RUNTIME_DIR="/run/user/${target_uid}" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${target_uid}/bus" \
            systemctl --user restart kde-baloo.service 2>/dev/null || \
        run_as_user env XDG_RUNTIME_DIR="/run/user/${target_uid}" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${target_uid}/bus" \
            balooctl6 check >/dev/null 2>&1 || true
    fi
fi

backup_user_file "$USER_HOME/.config/MangoHud/MangoHud.conf"
run_as_user tee "$USER_HOME/.config/MangoHud/MangoHud.conf" > /dev/null << 'EOF'
# Скрыть оверлей при запуске игры (экран чистый; показать/скрыть — Правый Shift + F12).
# Закомментируйте строку ниже (#no_display), если хотите видеть HUD сразу при запуске.
no_display
toggle_hud=Shift_R+F12

# Позиция и внешний вид
position=top-left
font_size=20
background_alpha=0.4
round_corners=6

# Основные метрики: FPS, время кадра, GPU/CPU, память
fps
frametime
frame_timing=1
gpu_stats
gpu_temp
gpu_core_clock
gpu_power
cpu_stats
cpu_temp
vram
ram

# Драйвер, Wine/Proton и статус GameMode (GAMEMODE ON/OFF)
vulkan_driver
wine
gamemode
EOF

sudo tee /usr/local/bin/nvgame > /dev/null << 'EOF'
#!/usr/bin/env bash
if [[ $# -eq 0 ]]; then
    echo "Использование в Steam: nvgame %command%" >&2
    echo "Без MangoHud (на крайний случай): NVGAME_NO_HUD=1 nvgame %command%" >&2
    exit 1
fi

if [[ $EUID -eq 0 ]]; then
    echo "nvgame: не запускайте от root (Steam/Proton не любят root-окружение)" >&2
    exit 1
fi

export __NV_PRIME_RENDER_OFFLOAD=1
export __GLX_VENDOR_LIBRARY_NAME=nvidia
# __VK_LAYER_NV_optimus=NVIDIA_only скрывает встроенную iGPU от Vulkan-приложений,
# чтобы игры гарантированно использовали только дискретную NVIDIA.
export __VK_LAYER_NV_optimus=NVIDIA_only

# Расширенный кэш шейдеров NVIDIA и DXVK на NVMe без автоочистки.
# ВНИМАНИЕ: кэш шейдеров NVIDIA может занимать до 10 ГБ на диске.
export __GL_SHADER_DISK_CACHE=1
export __GL_SHADER_DISK_CACHE_SIZE=10737418240
export __GL_SHADER_DISK_CACHE_SKIP_CLEANUP=1
export __GL_SHADER_DISK_CACHE_PATH="$HOME/.cache/nvidia/GLCache"
export DXVK_STATE_CACHE=1
export DXVK_STATE_CACHE_PATH="$HOME/.cache/dxvk"
# DXVK_ENABLE_NVAPI — актуальный флаг (Proton 9+ / Wine); PROTON_ENABLE_NVAPI — для Proton 8.
export DXVK_ENABLE_NVAPI=1
export PROTON_ENABLE_NVAPI=1

mkdir -p "$__GL_SHADER_DISK_CACHE_PATH" "$DXVK_STATE_CACHE_PATH" 2>/dev/null || true

if [[ "${NVGAME_NO_HUD:-0}" != "1" ]] && command -v mangohud >/dev/null 2>&1; then
    if command -v gamemoderun >/dev/null 2>&1; then
        exec mangohud gamemoderun "$@"
    else
        exec mangohud "$@"
    fi
elif command -v gamemoderun >/dev/null 2>&1; then
    exec gamemoderun "$@"
else
    exec "$@"
fi
EOF
sudo chmod 0755 /usr/local/bin/nvgame
command -v restorecon >/dev/null 2>&1 && sudo restorecon -F /usr/local/bin/nvgame || true

STEP="установка Starship, шрифта JetBrainsMono Nerd Font и настройка Fish / Konsole / Nano"
STEP_TS=$SECONDS
echo -e "\n${YELLOW}[4/5] Установка Starship, JetBrainsMono Nerd Font и настройка Fish + Konsole...${NC}"
if ! command -v starship >/dev/null 2>&1; then
    echo ">>> Установка Starship из релизов GitHub..."
    TMP_TAR="$(mktemp --suffix=.tar.gz)"
    curl -fL --progress-bar --connect-timeout 10 --speed-limit 10240 --speed-time 15 --max-time 180 --retry 3 --retry-delay 2 "https://github.com/starship/starship/releases/latest/download/starship-x86_64-unknown-linux-gnu.tar.gz" -o "$TMP_TAR"
    tar -tzf "$TMP_TAR" >/dev/null
    sudo tar -xzf "$TMP_TAR" -C /usr/local/bin starship
    sudo chmod 0755 /usr/local/bin/starship
    command -v restorecon >/dev/null 2>&1 && sudo restorecon -F /usr/local/bin/starship || true
    rm -f "$TMP_TAR"
    TMP_TAR=""
    echo "Starship успешно установлен."
else
    echo "Starship уже установлен: $(command -v starship)"
fi

echo ">>> Установка JetBrainsMono Nerd Font из релизов GitHub..."
FONT_DIR="$USER_HOME/.local/share/fonts/JetBrainsMonoNerd"
run_as_user mkdir -p "$FONT_DIR"

FONTS_FAMILIES="$(run_as_user fc-list : family 2>/dev/null || true)"
has_nerd_files=0
if compgen -G "${FONT_DIR}/*Nerd*" >/dev/null 2>&1 || compgen -G "${FONT_DIR}/JetBrainsMono*" >/dev/null 2>&1; then
    has_nerd_files=1
fi
if ! grep -qi "JetBrainsMono Nerd Font" <<< "$FONTS_FAMILIES" && [[ "$has_nerd_files" -eq 0 ]]; then
    TMP_ZIP="$(mktemp --suffix=.zip)"
    curl -fL --progress-bar --connect-timeout 10 --speed-limit 10240 --speed-time 15 --max-time 180 --retry 3 --retry-delay 2 "https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.zip" -o "$TMP_ZIP"
    unzip -t "$TMP_ZIP" >/dev/null
    chmod 0644 "$TMP_ZIP"
    run_as_user unzip -qo -j "$TMP_ZIP" "*.ttf" "*.otf" -d "$FONT_DIR" 2>/dev/null || \
        run_as_user unzip -qo -j "$TMP_ZIP" "*.ttf" -d "$FONT_DIR" 2>/dev/null || \
        run_as_user unzip -qo -j "$TMP_ZIP" "*.otf" -d "$FONT_DIR"
    rm -f "$TMP_ZIP"
    TMP_ZIP=""
    run_as_user fc-cache -fv >/dev/null 2>&1 || true
    echo "JetBrainsMono Nerd Font успешно установлен."
else
    echo "JetBrainsMono Nerd Font уже установлен."
fi

FONT_NAME="JetBrainsMono Nerd Font"
FONT_SIZE="10"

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

alias upd='sudo dnf upgrade -y --refresh'
alias clean='sudo dnf autoremove -y && sudo dnf clean all'
alias gpuinfo='nvidia-smi'

if status is-interactive
    starship init fish | source

    functions -q _starship_fish_prompt; and functions -e _starship_fish_prompt
    functions -c fish_prompt _starship_fish_prompt
    function fish_prompt
        if set -q CMD_DURATION; and test $CMD_DURATION -gt 2000
            set -l total_s (math -s0 "$CMD_DURATION / 1000")
            set -l m (math -s0 "$total_s / 60")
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
Wallpaper=
EOF

backup_user_file "$USER_HOME/.local/share/konsole/Fish.profile"
run_as_user tee "$USER_HOME/.local/share/konsole/Fish.profile" > /dev/null << EOF
[Appearance]
ColorScheme=Newbl1nk
Font=${FONT_NAME},${FONT_SIZE},-1,5,400,0,0,0,0,0,0,0,0,0,0,1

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
echo -e "${GREEN}✔ Starship, шрифт Nerd Font и оболочка Fish настроены за $(format_duration $(( SECONDS - STEP_TS ))).${NC}"

STEP="смена оболочки пользователя на Fish"
echo -e "\n${YELLOW}[5/5] Назначение /usr/bin/fish оболочкой по умолчанию для пользователя ${TARGET_USER}...${NC}"
FISH_BIN="/usr/bin/fish"
if [[ -x "$FISH_BIN" ]]; then
    for shell_path in "/usr/bin/fish" "/bin/fish"; do
        if ! grep -qx "$shell_path" /etc/shells 2>/dev/null; then
            echo "$shell_path" | sudo tee -a /etc/shells > /dev/null
        fi
    done
    sudo usermod -s "$FISH_BIN" "$TARGET_USER"
fi

graceful_reboot() {
    local target_user="${TARGET_USER:-${SUDO_USER:-${USER:-$(id -un)}}}"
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

FINISHED=1
TOTAL_TIME="$(format_duration $(( SECONDS - START_TS )))"
DOCS_BASE="$USER_HOME/Документы"
[[ -d "$DOCS_BASE" ]] || DOCS_BASE="$USER_HOME/Documents"
REPO_TARGET="$DOCS_BASE/Fedora"
[[ -d "$REPO_TARGET" ]] || REPO_TARGET="$USER_HOME/Fedora"
if [[ -d "$REPO_TARGET/.git" ]]; then
    REPO_STATUS="готов ($REPO_TARGET)"
elif [[ -d "$REPO_TARGET" ]]; then
    REPO_STATUS="каталог создан, но это не git-репозиторий ($REPO_TARGET)"
else
    REPO_STATUS="не клонирован (проверьте сеть или склонируйте вручную)"
fi
FFMPEG_VER="$(ffmpeg -version 2>/dev/null | awk 'NR==1{print $3}' | sed 's/^n//' || echo 'установлен')"
echo -e "\n${GREEN}======================================================================${NC}"
echo -e "${GREEN}  ЭТАП 2 ЗАВЕРШЁН! Перед запуском Этапа 3 необходима перезагрузка.    ${NC}"
echo -e "${GREEN}======================================================================${NC}"
echo -e "${CYAN}  Сводка Этапа 2:${NC}"
echo -e "    • Время выполнения : ${TOTAL_TIME}"
echo -e "    • Мультимедиа/игры : ffmpeg ${FFMPEG_VER} | враппер /usr/local/bin/nvgame (MangoHud + GameMode)"
echo -e "    • Оболочка и репо  : Fish (/usr/bin/fish) + Konsole | Репо: ${REPO_STATUS}"
prompt_reboot_timer