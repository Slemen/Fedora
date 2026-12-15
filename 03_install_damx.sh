#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# ЭТАП 3: УСТАНОВКА DIV ACER MANAGER MAX (DAMX) ДЛЯ ACER NITRO V15-51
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
WORK_BASE="$(mktemp -d /tmp/damx_install.XXXXXX)"
WORK_DAMX="${WORK_BASE}/damx"
ORIG_DIR="$(pwd)"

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
    cd "$ORIG_DIR" 2>/dev/null || cd /tmp
    if [[ -n "$SUDO_PID" ]]; then
        pkill -P "$SUDO_PID" 2>/dev/null || true
        kill "$SUDO_PID" 2>/dev/null || true
    fi
    if [[ -n "$WORK_BASE" && -d "$WORK_BASE" ]]; then
        rm -rf "$WORK_BASE" 2>/dev/null || sudo -n rm -rf "$WORK_BASE" 2>/dev/null || true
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

wait_for_dnf_lock

LATEST_INSTALLED_KERNEL=$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-core 2>/dev/null | sort -V | tail -n 1 || true)
RUNNING_KERNEL=$(uname -r)
if [[ -n "$LATEST_INSTALLED_KERNEL" && "$LATEST_INSTALLED_KERNEL" != "$RUNNING_KERNEL" ]]; then
    echo -e "${RED}Ошибка: система работает на старом ядре (${RUNNING_KERNEL}), но установлено новое (${LATEST_INSTALLED_KERNEL}).${NC}" >&2
    echo -e "${YELLOW}Сначала перезагрузите ноутбук (пункт 5 в меню), чтобы загрузилось новое ядро, и запустите Этап 3 снова.${NC}" >&2
    exit 1
fi

sudo -v
( while kill -0 "$PARENT_PID" 2>/dev/null; do sleep 50; sudo -n true 2>/dev/null || exit 0; done ) </dev/null >/dev/null 2>&1 &
SUDO_PID=$!

echo -e "${CYAN}======================================================================${NC}"
echo -e "${CYAN}  ЭТАП 3: УСТАНОВКА DIV ACER MANAGER MAX (DAMX) (ACER NITRO V15-51)   ${NC}"
echo -e "${CYAN}======================================================================${NC}"

STEP="установка сборочных зависимостей"
echo -e "\n${YELLOW}[1/3] Установка зависимостей для сборки модуля ядра linuwu_sense (${RUNNING_KERNEL})...${NC}"
if rpm -q "kernel-devel-${RUNNING_KERNEL}" >/dev/null 2>&1 || \
   [[ -n "$(dnf repoquery -q "kernel-devel-${RUNNING_KERNEL}" 2>/dev/null || true)" ]]; then
    sudo dnf install -y "kernel-devel-${RUNNING_KERNEL}" kernel-headers gcc make tar xz
else
    echo -e "${YELLOW}[!] Пакет kernel-devel-${RUNNING_KERNEL} не найден в репозиториях.${NC}"
    echo -e "${YELLOW}    Устанавливаем актуальный kernel-devel — модуль linuwu_sense может собраться не для текущего ядра.${NC}"
    echo -e "${YELLOW}    Рекомендуется перезагрузиться в актуальное ядро и повторить Этап 3.${NC}"
    sudo dnf install -y kernel-devel kernel-headers gcc make tar xz
fi

STEP="поиск или автозагрузка архива DAMX"
echo -e "\n${YELLOW}[2/3] Поиск локального архива DAMX-*.tar.xz или автозагрузка с GitHub...${NC}"
rm -rf "$WORK_DAMX"
mkdir -p "$WORK_DAMX"

if [[ -d "$USER_HOME/Документы" ]]; then
    ARCHIVE_STORE="$USER_HOME/Документы/damx-archives"
    DOWNLOAD_DIR="$USER_HOME/Документы"
elif [[ -d "$USER_HOME/Documents" ]]; then
    ARCHIVE_STORE="$USER_HOME/Documents/damx-archives"
    DOWNLOAD_DIR="$USER_HOME/Documents"
else
    ARCHIVE_STORE="$USER_HOME/Документы/damx-archives"
    DOWNLOAD_DIR="$USER_HOME/Документы"
fi

SEARCH_DIRS=()
[[ -d "$USER_HOME/Документы" ]] && SEARCH_DIRS+=("$USER_HOME/Документы")
[[ -d "$USER_HOME/Documents" ]] && SEARCH_DIRS+=("$USER_HOME/Documents")

LOCAL_ARCHIVE=""
if [[ ${#SEARCH_DIRS[@]} -gt 0 ]]; then
    LOCAL_ARCHIVE=$(find "${SEARCH_DIRS[@]}" -maxdepth 3 -name "DAMX-*.tar.xz" ! -path "$USER_HOME/Документы/damx-archives/*" ! -path "$USER_HOME/Documents/damx-archives/*" 2>/dev/null | sort -V | tail -n 1 || true)
fi

if [[ -z "$LOCAL_ARCHIVE" || ! -f "$LOCAL_ARCHIVE" ]]; then
    echo -e "${CYAN}Новый архив в ${DOWNLOAD_DIR} не найден. Пробуем скачать свежий релиз DAMX через GitHub API...${NC}"
    API_JSON="$(curl -fsSL --connect-timeout 10 --max-time 20 -H "Accept: application/vnd.github+json" \
        "https://api.github.com/repos/PXDiv/Div-Acer-Manager-Max/releases/latest" 2>/dev/null || true)"

    DOWNLOAD_URL=""
    ASSET_NAME=""
    RELEASE_TAG=""
    if [[ -n "$API_JSON" ]]; then
        read -r RELEASE_TAG ASSET_NAME DOWNLOAD_URL < <(python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
    tag = data.get("tag_name", "latest") or "latest"
    for asset in data.get("assets", []):
        name = asset.get("name", "")
        url = asset.get("browser_download_url", "")
        if name.startswith("DAMX-") and name.endswith(".tar.xz") and url:
            print(tag, name, url)
            break
except Exception:
    pass
' <<< "$API_JSON" || true) || true
    fi

    if [[ -n "$DOWNLOAD_URL" && -n "$ASSET_NAME" ]]; then
        run_as_user mkdir -p "$DOWNLOAD_DIR"
        CANDIDATE_FILE="${DOWNLOAD_DIR}/${ASSET_NAME}"
        echo -e "${CYAN}Загрузка релиза DAMX ${RELEASE_TAG:-latest} (${ASSET_NAME})...${NC}"
        if run_as_user curl -fL --progress-bar --connect-timeout 10 --speed-limit 10240 --speed-time 15 --max-time 180 --retry 2 \
            "$DOWNLOAD_URL" -o "$CANDIDATE_FILE" && tar -tJf "$CANDIDATE_FILE" >/dev/null 2>&1; then
            LOCAL_ARCHIVE="$CANDIDATE_FILE"
            echo -e "${GREEN}Архив успешно загружен: ${LOCAL_ARCHIVE}${NC}"
        else
            rm -f "$CANDIDATE_FILE"
            echo -e "${YELLOW}[!] Не удалось скачать или проверить архив с GitHub. Переход на локальный поиск...${NC}"
        fi
    else
        echo -e "${YELLOW}[!] GitHub API недоступен или сработал лимит запросов. Переход на локальный поиск...${NC}"
    fi
fi

if [[ -z "$LOCAL_ARCHIVE" || ! -f "$LOCAL_ARCHIVE" ]]; then
    STORE_DIRS=()
    [[ -d "$USER_HOME/Документы/damx-archives" ]] && STORE_DIRS+=("$USER_HOME/Документы/damx-archives")
    [[ -d "$USER_HOME/Documents/damx-archives" ]] && STORE_DIRS+=("$USER_HOME/Documents/damx-archives")
    if [[ ${#STORE_DIRS[@]} -gt 0 ]]; then
        LOCAL_ARCHIVE=$(find "${STORE_DIRS[@]}" -maxdepth 2 -name "DAMX-*.tar.xz" 2>/dev/null | sort -V | tail -n 1 || true)
    fi
fi

if [[ -z "$LOCAL_ARCHIVE" || ! -f "$LOCAL_ARCHIVE" ]]; then
    echo -e "${RED}Архив DAMX-*.tar.xz не найден ни на GitHub, ни в ${USER_HOME}/Документы.${NC}" >&2
    echo -e "${YELLOW}Скачайте архив вручную из официального репозитория PXDiv / Div-Acer-Manager-Max (раздел Releases на GitHub).${NC}" >&2
    echo -e "${YELLOW}Положите скачанный файл в папку ${USER_HOME}/Документы и запустите Этап 3 снова.${NC}" >&2
    exit 1
fi

echo -e "${GREEN}Используется архив: ${LOCAL_ARCHIVE}${NC}"
DAMX_STAGE_ARCHIVE="${WORK_BASE}/damx.tar.xz"
cp "$LOCAL_ARCHIVE" "$DAMX_STAGE_ARCHIVE"

if ! tar -tJf "$DAMX_STAGE_ARCHIVE" >/dev/null 2>&1; then
    echo -e "${RED}Файл ${LOCAL_ARCHIVE} повреждён или не является корректным архивом .tar.xz.${NC}" >&2
    exit 1
fi

STEP="распаковка, очистка старого DKMS и запуск установщика DAMX"
STEP_TS=$SECONDS
echo -e "\n${YELLOW}[3/3] Распаковка и установка Div Acer Manager Max...${NC}"
tar -xJf "$DAMX_STAGE_ARCHIVE" -C "$WORK_DAMX"

if command -v dkms >/dev/null 2>&1; then
    while IFS= read -r dkms_entry; do
        [[ -n "$dkms_entry" ]] && sudo dkms remove "$dkms_entry" --all 2>/dev/null || true
    done < <(dkms status 2>/dev/null | awk -F'[,:]' '/linuwu[-_]sense/ {
        mod=$1; ver=$2;
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", mod);
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", ver);
        if (mod != "" && ver != "") printf "%s/%s\n", mod, ver;
    }' | sort -u)
fi

find_linuwu_dir() {
    local src_file d
    src_file="$(find "$WORK_DAMX" -name "linuwu*sense.c" | head -n 1 || true)"
    [[ -n "$src_file" ]] || return 1
    d="$(dirname "$src_file")"
    while [[ "$d" != "/" ]]; do
        if [[ -f "$d/Makefile" ]]; then
            printf '%s' "$d"
            return 0
        fi
        if [[ "$d" == "$WORK_DAMX" ]]; then
            break
        fi
        d="$(dirname "$d")"
    done
    return 1
}

# strncpy -> strscpy патчим ТОЛЬКО если модуль не собирается как есть.
# ВНИМАНИЕ: семантика меняется — strscpy не добивает буфер нулями и возвращает -E2BIG
# при усечении. Патч проверен автором на linuwu_sense для Acer Nitro V15-51; для других
# модулей/ядер он может привести к неверному поведению или утечке данных ядра.
# Если модуль собирается без патча — патч не применяется.
LINUWU_PROBE_SRC="$(find_linuwu_dir || true)"
if [[ -n "$LINUWU_PROBE_SRC" ]]; then
    PROBE_DIR="${WORK_BASE}/probe"
    PROBE_LOG="${WORK_BASE}/linuwu-probe.log"
    rm -rf "$PROBE_DIR"
    cp -r "$LINUWU_PROBE_SRC" "$PROBE_DIR"
    if ( cd "$PROBE_DIR" && make KVER="$RUNNING_KERNEL" KERNELRELEASE="$RUNNING_KERNEL" clean all ) >"$PROBE_LOG" 2>&1; then
        echo -e "${GREEN}Пробная сборка linuwu_sense прошла без правок исходников.${NC}"
    elif grep -rqE '\bstrncpy\(' "$LINUWU_PROBE_SRC" --include='*.c' --include='*.h' 2>/dev/null && \
         grep -qE '\bstrscpy\(' "/lib/modules/${RUNNING_KERNEL}/build/include/linux/string.h" \
             "/lib/modules/${RUNNING_KERNEL}/build/include/linux/fortify-string.h" 2>/dev/null; then
        echo -e "${YELLOW}[!] Пробная сборка не удалась — применяем патч strncpy -> strscpy. Изменяемые места:${NC}"
        grep -rnE '\bstrncpy\(' "$LINUWU_PROBE_SRC" --include='*.c' --include='*.h' 2>/dev/null || true
        find "$WORK_DAMX" -path "*/linuwu*" \( -name "*.c" -o -name "*.h" \) -exec sed -i -E 's/\bstrncpy\(/strscpy(/g' {} +
    else
        echo -e "${YELLOW}[!] Пробная сборка linuwu_sense не удалась, и причина не в strncpy. Хвост лога:${NC}"
        tail -n 15 "$PROBE_LOG" 2>/dev/null || true
    fi
    rm -rf "$PROBE_DIR"
fi

DAMX_ROOT="$(find "$WORK_DAMX" -mindepth 1 -maxdepth 2 -type d \( -iname "*damx*" -o -iname "*acer*manager*" \) | head -n 1 || true)"
SEARCH_ROOT="${DAMX_ROOT:-$WORK_DAMX}"
echo -e "${CYAN}[i] Корень установщика DAMX: ${SEARCH_ROOT}${NC}"

INSTALL_SCRIPT=$(find "$SEARCH_ROOT" -maxdepth 3 -name "setup.sh" | head -n 1 || true)
if [[ -z "$INSTALL_SCRIPT" ]]; then
    INSTALL_SCRIPT=$(find "$SEARCH_ROOT" -maxdepth 3 -name "install.sh" | head -n 1 || true)
fi

if [[ -z "$INSTALL_SCRIPT" ]]; then
    echo -e "${RED}Не найден внутренний скрипт setup.sh/install.sh внутри архива DAMX.${NC}" >&2
    exit 1
fi

chmod +x "$INSTALL_SCRIPT"
cd "$(dirname "$INSTALL_SCRIPT")"
if ! sudo env HOME="$USER_HOME" ./"$(basename "$INSTALL_SCRIPT")" </dev/tty; then
    echo -e "${RED}Ошибка: внутренний установщик DAMX завершился с ошибкой.${NC}" >&2
    exit 1
fi

if command -v restorecon >/dev/null 2>&1; then
    sudo restorecon -RF /usr/bin/DAMX /usr/local/bin/DAMX /usr/lib/systemd/system/damx* /etc/systemd/system/damx* 2>/dev/null || true
fi

LINUWU_DIR="$(find_linuwu_dir || true)"
if [[ -n "$LINUWU_DIR" && -f "$LINUWU_DIR/Makefile" ]]; then
    sudo rm -rf /usr/src/linuwu-sense
    sudo cp -r "$LINUWU_DIR" /usr/src/linuwu-sense

    sudo mkdir -p /usr/local/libexec
    sudo tee /usr/local/libexec/linuwu-sense-rebuild.sh > /dev/null << 'EOF'
#!/usr/bin/env bash
set -euo pipefail

KVER="$(uname -r)"
SRC_DIR="/usr/src/linuwu-sense"
MOD_DIR="/lib/modules/${KVER}/extra"

[[ -d "$SRC_DIR" && -f "$SRC_DIR/Makefile" ]] || exit 0
[[ -d "/lib/modules/${KVER}/build" ]] || exit 0

if ! ls "${MOD_DIR}"/linuwu_sense.ko* >/dev/null 2>&1; then
    make -C "$SRC_DIR" KVER="$KVER" KERNELRELEASE="$KVER" clean all
    make -C "$SRC_DIR" KVER="$KVER" KERNELRELEASE="$KVER" install
    depmod -a "$KVER"
fi

modprobe linuwu_sense 2>/dev/null || true
EOF
    sudo chmod +x /usr/local/libexec/linuwu-sense-rebuild.sh
    command -v restorecon >/dev/null 2>&1 && sudo restorecon -RF /usr/src/linuwu-sense /usr/local/libexec/linuwu-sense-rebuild.sh || true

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
    sudo tee /etc/systemd/system/damx-daemon.service.d/wait-module.conf > /dev/null << 'EOF'
[Unit]
Wants=linuwu-sense-rebuild.service
After=linuwu-sense-rebuild.service
EOF

    sudo systemctl daemon-reload
    sudo systemctl enable linuwu-sense-rebuild.service
fi

run_as_user mkdir -p "$ARCHIVE_STORE"
DEST_ARCHIVE="$ARCHIVE_STORE/$(basename "$LOCAL_ARCHIVE")"
if [[ "$LOCAL_ARCHIVE" != "$DEST_ARCHIVE" ]]; then
    if mv -f "$LOCAL_ARCHIVE" "$DEST_ARCHIVE" 2>/dev/null; then
        chown "$TARGET_USER:$(id -gn "$TARGET_USER" 2>/dev/null || echo "$TARGET_USER")" "$DEST_ARCHIVE" 2>/dev/null || true
    else
        run_as_user mv -f "$LOCAL_ARCHIVE" "$DEST_ARCHIVE"
    fi
    echo -e "${CYAN}Архив сохранён в ${ARCHIVE_STORE} (резервная копия на случай повторной установки DAMX).${NC}"
    echo -e "${CYAN}Для автопересборки linuwu_sense при обновлении ядра (linuwu-sense-rebuild.service) используются исходники в /usr/src/linuwu-sense.${NC}"
fi
echo -e "${GREEN}✔ Установка и настройка DAMX выполнены за $(format_duration $(( SECONDS - STEP_TS ))).${NC}"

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
SENSE_STATE="не загружен (активируется после перезагрузки)"
lsmod | grep "^linuwu_sense" >/dev/null && SENSE_STATE="загружен в ядро"
REBUILD_STATE="отключён"
systemctl is-enabled --quiet linuwu-sense-rebuild.service 2>/dev/null && REBUILD_STATE="включён"
echo -e "\n${GREEN}======================================================================${NC}"
echo -e "${GREEN}  DIV ACER MANAGER MAX (DAMX) УСПЕШНО УСТАНОВЛЕН!                     ${NC}"
echo -e "${CYAN}  Подсказка: клавишу Nitro для запуска команды DAMX назначьте сами в  ${NC}"
echo -e "${CYAN}  Параметры системы KDE -> Клавиатура -> Комбинации клавиш.           ${NC}"
echo -e "${GREEN}======================================================================${NC}"
echo -e "${CYAN}  Сводка Этапа 3:${NC}"
echo -e "    • Время выполнения : ${TOTAL_TIME}"
echo -e "    • Модуль ядра      : linuwu_sense (${SENSE_STATE}) | автопересборка: ${REBUILD_STATE}"
echo -e "    • Архив DAMX       : ${DEST_ARCHIVE:-$ARCHIVE_STORE}"
prompt_reboot_timer