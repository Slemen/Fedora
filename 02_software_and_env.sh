#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# ЭТАП 2: МУЛЬТИМЕДИА, STEAM, GAMEMODE, NVGAME, УТИЛИТЫ И ТЕРМИНАЛ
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
TMP_TAR=""
TMP_ZIP=""

on_exit() {
    local rc=$?
    rm -f "$TMP_TAR" "$TMP_ZIP"
    if [[ -n "$SUDO_PID" ]]; then
        kill "$SUDO_PID" 2>/dev/null || true
    fi
    if [[ $FINISHED -eq 0 && $rc -ne 0 ]]; then
        echo -e "\n${RED}[ОШИБКА] Скрипт остановлен на шаге: ${STEP}. Исправьте причину выше и запустите снова.${NC}" >&2
    fi
}
trap on_exit EXIT

TARGET_USER="${SUDO_USER:-$USER}"
if [[ "$TARGET_USER" == "root" ]]; then
    echo -e "${RED}Ошибка: не запускайте скрипт из чистого root-сеанса (используйте обычного пользователя).${NC}" >&2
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

if ! ping -c 1 -W 3 fedoraproject.org >/dev/null 2>&1; then
    echo -e "${RED}Ошибка: нет подключения к интернету (не удалось достучаться до fedoraproject.org). Проверьте сеть и повторите.${NC}" >&2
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
echo -e "${CYAN}  ЭТАП 2: КОДЕКИ, STEAM, GAMEMODE, NVGAME И ТЕРМИНАЛ (NITRO V15-51)   ${NC}"
echo -e "${CYAN}======================================================================${NC}"

STEP="установка мультимедиа-кодеков и драйвера VA-API"
echo -e "\n${YELLOW}[1/5] Установка полных кодеков FFmpeg, GStreamer и libva-nvidia-driver...${NC}"
if rpm -q ffmpeg-free >/dev/null 2>&1; then
    sudo dnf swap -y ffmpeg-free ffmpeg --allowerasing
else
    sudo dnf install -y ffmpeg
fi
sudo dnf install -y gstreamer1-plugins-bad-freeworld gstreamer1-plugins-ugly libva-nvidia-driver

STEP="установка Steam, GameMode, утилит и словаря"
echo -e "\n${YELLOW}[2/5] Установка Steam, GameMode, Fish, Git, Kate, ADB и Hunspell-RU...${NC}"
sudo dnf install -y steam gamemode fish nano-default-editor unzip git kate android-tools hunspell-ru
sudo usermod -aG gamemode "$TARGET_USER"

STEP="настройка звука PipeWire и враппера nvgame"
echo -e "\n${YELLOW}[3/5] Настройка PipeWire, исключения Steam в Baloo и nvgame...${NC}"
run_as_user mkdir -p "$USER_HOME/.config/pipewire/pipewire.conf.d" "$USER_HOME/.local/share/Steam" "$USER_HOME/.cache/nvidia/GLCache"

run_as_user tee "$USER_HOME/.config/pipewire/pipewire.conf.d/99-gaming-latency.conf" > /dev/null << 'EOF'
context.properties = {
    default.clock.rate = 48000
}
EOF

if command -v balooctl6 >/dev/null 2>&1; then
    baloo_rc="$USER_HOME/.config/baloofilerc"
    steam_exclude_entry="${USER_HOME}/.local/share/Steam/"
    steam_exclude_line="exclude folders[\$e]=${steam_exclude_entry}"
    if [[ ! -f "$baloo_rc" ]]; then
        printf '[General]\ndbVersion=2\n%s\n' "$steam_exclude_line" | run_as_user tee "$baloo_rc" >/dev/null
    else
        run_as_user python3 - "$baloo_rc" "$steam_exclude_entry" "$steam_exclude_line" << 'PY'
import sys, pathlib

p = pathlib.Path(sys.argv[1])
steam_dir = sys.argv[2]
default_line = sys.argv[3]

lines = p.read_text(encoding="utf-8").splitlines()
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
    out.append(default_line)

p.write_text("\n".join(out) + "\n", encoding="utf-8")
PY
    fi
    if run_as_user test -n "${XDG_RUNTIME_DIR:-}" -a -S "${XDG_RUNTIME_DIR}/bus"; then
        run_as_user balooctl6 suspend || true
        run_as_user balooctl6 resume || true
    fi
fi

sudo tee /usr/local/bin/nvgame > /dev/null << 'EOF'
#!/usr/bin/env bash
export __NV_PRIME_RENDER_OFFLOAD=1
export __GLX_VENDOR_LIBRARY_NAME=nvidia
export __VK_LAYER_NV_optimus=NVIDIA_only

# Расширенный кэш шейдеров NVIDIA и DXVK на NVMe (10 ГБ) без автоочистки
export __GL_SHADER_DISK_CACHE=1
export __GL_SHADER_DISK_CACHE_SIZE=10737418240
export __GL_SHADER_DISK_CACHE_SKIP_CLEANUP=1
export __GL_SHADER_DISK_CACHE_PATH="$HOME/.cache/nvidia/GLCache"
export DXVK_STATE_CACHE=1
export DXVK_STATE_CACHE_PATH="$HOME/.cache/nvidia"

mkdir -p "$__GL_SHADER_DISK_CACHE_PATH" "$DXVK_STATE_CACHE_PATH"
exec gamemoderun "$@"
EOF
sudo chmod +x /usr/local/bin/nvgame

STEP="установка Starship, шрифта JetBrainsMono Nerd Font и настройка Fish / Konsole / Nano"
echo -e "\n${YELLOW}[4/5] Установка Starship, JetBrainsMono Nerd Font и настройка Fish + Konsole...${NC}"
if ! command -v starship >/dev/null 2>&1; then
    echo ">>> Установка Starship из релизов GitHub..."
    TMP_TAR="$(mktemp --suffix=.tar.gz)"
    curl -fsSL --retry 3 "https://github.com/starship/starship/releases/latest/download/starship-x86_64-unknown-linux-gnu.tar.gz" -o "$TMP_TAR"
    tar -tzf "$TMP_TAR" >/dev/null
    sudo tar -xzf "$TMP_TAR" -C /usr/local/bin starship
    sudo chmod +x /usr/local/bin/starship
    rm -f "$TMP_TAR"
    TMP_TAR=""
    echo "Starship успешно установлен."
else
    echo "Starship уже установлен: $(command -v starship)"
fi

echo ">>> Установка JetBrainsMono Nerd Font из релизов GitHub..."
FONT_DIR="$USER_HOME/.local/share/fonts/JetBrainsMonoNerd"
run_as_user mkdir -p "$FONT_DIR"

if [[ -z "$(find "$FONT_DIR" -maxdepth 1 -name "JetBrainsMonoNerdFont-*.ttf" 2>/dev/null)" ]]; then
    TMP_ZIP="$(mktemp --suffix=.zip)"
    curl -fsSL --retry 3 "https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.zip" -o "$TMP_ZIP"
    unzip -t "$TMP_ZIP" >/dev/null
    run_as_user unzip -qo "$TMP_ZIP" -d "$FONT_DIR" "*.ttf"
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

run_as_user tee "$USER_HOME/.config/fish/config.fish" > /dev/null << 'EOF'
set -g -x fish_greeting ''

alias upd='sudo dnf upgrade -y --refresh'
alias clean='sudo dnf autoremove -y && sudo dnf clean all'
alias gpuinfo='nvidia-smi'

if status is-interactive
    starship init fish | source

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

run_as_user tee "$USER_HOME/.local/share/konsole/Fish.profile" > /dev/null << EOF
[Appearance]
ColorScheme=Newbl1nk
Font=${FONT_NAME},${FONT_SIZE},-1,5,400,0,0,0,0,0,0,0,0,0,0,1

[General]
Command=/usr/bin/fish
Name=Fish
Parent=FALLBACK/
EOF

run_as_user kwriteconfig6 --file "$USER_HOME/.config/konsolerc" --group "Desktop Entry" --key "DefaultProfile" "Fish.profile" || true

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
sudo install -m 0644 -o root -g root "$USER_HOME/.nanorc" /root/.nanorc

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

FINISHED=1
echo -e "\n${GREEN}======================================================================${NC}"
echo -e "${GREEN}  ЭТАП 2 ЗАВЕРШЁН! Выполните перезагрузку перед запуском Этапа 3.     ${NC}"
echo -e "${GREEN}======================================================================${NC}"
