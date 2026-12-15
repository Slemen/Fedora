#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# ИНТЕРАКТИВНОЕ МЕНЮ УСТАНОВКИ И НАСТРОЙКИ FEDORA KDE (ACER NITRO V15-51)
# ВНИМАНИЕ: Скрипт создан автором под собственные нужды и конкретное железо
# (Acer Nitro V15-51). Автор не несёт ответственности за последствия его использования.
# ==============================================================================

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
RED='\033[0;31m'
NC='\033[0m'

if [[ ! -r /dev/tty || ! -w /dev/tty ]]; then
    echo -e "\033[0;31mОшибка: требуется интерактивный терминал (TTY) для работы меню и скриптов.\033[0m" >&2
    exit 1
fi

REPO_RAW="https://raw.githubusercontent.com/Slemen/Fedora/main"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$(mktemp -d /tmp/fedora_slemen_post.XXXXXX)"

cleanup() {
    [[ -n "${WORK_DIR:-}" && -d "$WORK_DIR" ]] && rm -rf "$WORK_DIR" 2>/dev/null || true
    if [[ "${BASH_SOURCE[0]}" == /tmp/* && -f "${BASH_SOURCE[0]}" ]]; then
        rm -f "${BASH_SOURCE[0]}" 2>/dev/null || true
    fi
}
trap cleanup EXIT

run_step() {
    local script_name="$1"
    mkdir -p "$WORK_DIR"
    if [[ -f "${SCRIPT_DIR}/${script_name}" && "${SCRIPT_DIR}" != "/tmp" ]]; then
        echo -e "${CYAN}[Источник: локальный файл] Запуск скрипта: ${script_name}${NC}"
        bash "${SCRIPT_DIR}/${script_name}" </dev/tty
    else
        local url="${REPO_RAW}/${script_name}"
        echo -e "${CYAN}[Источник: ${url}] Загрузка с GitHub: ${script_name}${NC}"
        curl -fsSL --connect-timeout 10 --speed-limit 5120 --speed-time 15 --max-time 60 --retry 3 --retry-delay 2 "${url}?t=$(date +%s)" -o "${WORK_DIR}/${script_name}" || return $?
        chmod +x "${WORK_DIR}/${script_name}" || return $?
        local rc=0
        bash "${WORK_DIR}/${script_name}" </dev/tty || rc=$?
        rm -f "${WORK_DIR}/${script_name}"
        return "$rc"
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

if [[ "$(resolve_target_user)" == "root" ]]; then
    echo -e "${RED}Ошибка: запустите меню от имени обычного пользователя (не root).${NC}" >&2
    exit 1
fi

get_power_info() {
    local on_ac=0
    local bat_cap=""
    local ps_dir
    for ps_dir in /sys/class/power_supply/*; do
        [[ -d "$ps_dir" ]] || continue
        local p_type=""
        p_type="$(cat "$ps_dir/type" 2>/dev/null || true)"
        if [[ "$p_type" == "Mains" ]]; then
            [[ "$(cat "$ps_dir/online" 2>/dev/null || true)" == "1" ]] && on_ac=1
        elif [[ "$p_type" == "Battery" && -z "$bat_cap" ]]; then
            bat_cap="$(cat "$ps_dir/capacity" 2>/dev/null || true)"
        fi
    done

    if [[ $on_ac -eq 1 ]]; then
        printf 'СЕТЬ%s' "${bat_cap:+ (${bat_cap}%)}"
    elif [[ -n "$bat_cap" ]]; then
        printf 'БАТ (%s%%)' "$bat_cap"
    else
        printf 'н/д'
    fi
}

graceful_reboot() {
    local target_user
    target_user="$(resolve_target_user)"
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

    systemctl reboot 2>/dev/null || sudo reboot
}

# Ctrl+C во время отсчёта отменяет перезагрузку и возвращает в меню, а не убивает install.sh
reboot_with_countdown() {
    local total=6
    local bar_width=20
    local remaining="$total"
    local cancelled=0

    echo -e "\n${YELLOW}Подготовка к перезагрузке ноутбука... (нажмите Ctrl+C для отмены)${NC}"

    trap 'cancelled=1' INT

    while [[ $remaining -gt 0 ]]; do
        if [[ $cancelled -eq 1 ]]; then
            break
        fi
        local elapsed=$(( total - remaining ))
        local filled=$(( elapsed * bar_width / total ))
        [[ $filled -gt $bar_width ]] && filled=$bar_width
        local empty=$(( bar_width - filled ))
        local bar=""
        if [[ $filled -gt 0 ]]; then
            bar+="$(repeat_char '#' "$filled")"
        fi
        if [[ $empty -gt 0 ]]; then
            bar+="$(repeat_char '-' "$empty")"
        fi

        printf "\r${CYAN}[%s] Перезагрузка через %2d сек...${NC}" "$bar" "$remaining"
        # sleep в фоне + wait, чтобы SIGINT прерывал ожидание, а не убивал скрипт
        sleep 1 &
        wait $! 2>/dev/null || true
        remaining=$(( remaining - 1 ))
    done

    trap - INT

    if [[ $cancelled -eq 1 ]]; then
        printf "\r${YELLOW}Перезагрузка отменена. Возврат в меню...%*s${NC}\n" 20 ""
        return 0
    fi

    local full_bar
    full_bar="$(repeat_char '#' "$bar_width")"
    printf "\r${GREEN}[%s] Перезагрузка сейчас!${NC}%15s\n" "$full_bar" ""
    graceful_reboot
}

is_shutting_down() {
    local sys_state
    sys_state="$(systemctl is-system-running 2>/dev/null || true)"
    [[ "$sys_state" == "stopping" ]] && return 0
    pgrep -x "plasma-shutdown" >/dev/null 2>&1 && return 0
    if command -v systemctl >/dev/null 2>&1 && \
       { systemctl is-active --quiet systemd-reboot.target 2>/dev/null || \
         systemctl is-active --quiet systemd-poweroff.target 2>/dev/null; }; then
        return 0
    fi
    return 1
}

wait_for_menu_return() {
    while is_shutting_down; do
        sleep 2
    done
    read -rp "Нажмите Enter для возврата в меню..." </dev/tty
}

get_snapper_info() {
    if [[ ! -f /etc/snapper/configs/root ]]; then
        printf 'не настроен'
        return 0
    fi
    if sudo -n true >/dev/null 2>&1; then
        local last_line
        last_line="$(sudo -n snapper -c root list 2>/dev/null | awk -F'[|│]' 'NR>2 && $1 !~ /^[[:space:]]*0[[:space:]]*$/ {line=$0} END{print line}' || true)"
        if [[ -n "$last_line" ]]; then
            local num date_str
            num="$(awk -F'[|│]' '{gsub(/^[[:space:]]+|[[:space:]]+$/, "", $1); print $1}' <<< "$last_line")"
            date_str="$(awk -F'[|│]' '{gsub(/^[[:space:]]+|[[:space:]]+$/, "", $4); print $4}' <<< "$last_line")"
            printf '#%s (%s)' "$num" "${date_str:-без даты}"
            return 0
        fi
    fi
    printf 'требует sudo'
}

while true; do
    clear
    local_user="$(resolve_target_user)"
    running_kver="$(uname -r)"
    latest_kver="$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-core 2>/dev/null | sort -V | tail -n 1 || true)"
    latest_kver="${latest_kver:-$running_kver}"
    fedora_rel="$(rpm -E %fedora 2>/dev/null || echo '?')"
    free_root="$(df -P -h / 2>/dev/null | awk 'NR==2 {print $4}' || true)"
    free_root="${free_root:-н/д}"
    up_str="$(uptime -p 2>/dev/null | sed -e 's/^up //' -e 's/ years\?/ г/' -e 's/ months\?/ мес/' -e 's/ weeks\?/ нед/' -e 's/ days\?/ дн/' -e 's/ hours\?/ ч/' -e 's/ minutes\?/ мин/' -e 's/,//g' || true)"
    snap_info="$(get_snapper_info)"
    power_info="$(get_power_info)"
    nv_ver="$(rpm -q --queryformat '%{VERSION}' akmod-nvidia 2>/dev/null || true)"
    lsmod_out="$(lsmod 2>/dev/null || true)"

    nvidia_loaded=0
    if grep -qE '^nvidia(_drm|_modeset)?[[:space:]]' <<< "$lsmod_out"; then
        nvidia_loaded=1
    elif command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi -L >/dev/null 2>&1; then
        nvidia_loaded=1
    fi
    akmod_installed=0
    rpm -q akmod-nvidia >/dev/null 2>&1 && akmod_installed=1
    s1_files_ok=0
    if [[ -f /etc/sysctl.d/99-nitro-tweaks.conf ]] && \
       [[ -f /etc/snapper/configs/root ]] && \
       [[ -f /etc/udev/rules.d/99-gaming-optimizations.rules ]] && \
       [[ -f /etc/modprobe.d/watchdog.conf ]]; then
        s1_files_ok=1
    fi

    S1="[ ]"
    gpu_status="NVIDIA: не настроен"
    if [[ $akmod_installed -eq 1 && $s1_files_ok -eq 1 ]]; then
        if [[ $nvidia_loaded -eq 1 && "$running_kver" == "$latest_kver" ]]; then
            S1="${GREEN}[✓]${NC}"
            gpu_status="NVIDIA${nv_ver:+ $nv_ver}: активен"
        else
            S1="${YELLOW}[↻]${NC}"
            if [[ "$running_kver" != "$latest_kver" ]]; then
                gpu_status="NVIDIA: ждёт ребут (ядро ${latest_kver})"
            else
                gpu_status="NVIDIA${nv_ver:+ $nv_ver}: ждёт ребут (модуль не загружен)"
            fi
        fi
    elif [[ $akmod_installed -eq 1 || $s1_files_ok -eq 1 ]]; then
        S1="${YELLOW}[↻]${NC}"
        gpu_status="NVIDIA: настроен частично (повторите Этап 1)"
    fi

    user_shell="$(getent passwd "$local_user" 2>/dev/null | cut -d: -f7 || true)"
    local_home="$(getent passwd "$local_user" 2>/dev/null | cut -d: -f6 || true)"
    s2_files_ok=0
    if [[ -x /usr/local/bin/nvgame ]] && \
       command -v fish >/dev/null 2>&1 && \
       command -v gamemoderun >/dev/null 2>&1 && \
       [[ -f "${local_home:-${HOME:-}}/.config/fish/config.fish" ]] && \
       [[ -f "${local_home:-${HOME:-}}/.config/starship.toml" ]] && \
       [[ -f "${local_home:-${HOME:-}}/.local/share/konsole/Fish.profile" ]]; then
        s2_files_ok=1
    fi

    S2="[ ]"
    if [[ $s2_files_ok -eq 1 ]]; then
        if [[ "$user_shell" == "/usr/bin/fish" ]]; then
            S2="${GREEN}[✓]${NC}"
        else
            S2="${YELLOW}[↻]${NC}"
        fi
    fi

    damx_installed=0
    if command -v DAMX >/dev/null 2>&1 || [[ -x /usr/bin/DAMX ]]; then
        damx_installed=1
    fi
    linuwu_loaded=0
    grep -q "^linuwu_sense[[:space:]]" <<< "$lsmod_out" && linuwu_loaded=1
    linuwu_src_ok=0
    [[ -d /usr/src/linuwu-sense ]] && linuwu_src_ok=1

    S3="[ ]"
    sense_status="DAMX (кулеры/батарея): не установлен"
    if [[ $damx_installed -eq 1 && $linuwu_loaded -eq 1 ]]; then
        S3="${GREEN}[✓]${NC}"
        sense_status="DAMX (кулеры/батарея): активен"
    elif [[ $damx_installed -eq 1 && $linuwu_src_ok -eq 1 ]]; then
        S3="${YELLOW}[↻]${NC}"
        sense_status="DAMX: ждёт ребут (модуль ядра не загружен)"
    elif [[ $damx_installed -eq 1 || $linuwu_src_ok -eq 1 ]]; then
        S3="${YELLOW}[↻]${NC}"
        sense_status="DAMX: установлен частично (повторите Этап 3)"
    fi

    S4="   "
    verify_note=""
    # статус-файл теперь в ~/.cache — там, куда пишет 04_verify_setup.sh
    STATUS_FILE="${local_home:-${HOME:-}}/.cache/fedora_verify_last.status"
    if [[ -f "$STATUS_FILE" ]]; then
        v_raw="$(head -n 1 "$STATUS_FILE" 2>/dev/null | tr -d '[:space:]' || true)"
        v_score="${v_raw%%|*}"
        v_kver=""
        [[ "$v_raw" == *"|"* ]] && v_kver="${v_raw#*|}"
        if [[ "$v_score" =~ ^([0-9]+)/([0-9]+)$ ]]; then
            v_pass="${BASH_REMATCH[1]}"
            v_total="${BASH_REMATCH[2]}"
            if [[ -n "$v_kver" && "$v_kver" != "$running_kver" ]]; then
                S4="${YELLOW}[!]${NC}"
                verify_note=" ${YELLOW}(${v_score}, другое ядро — перепроверьте)${NC}"
            elif [[ "$v_total" -gt 0 && "$v_pass" -eq "$v_total" ]]; then
                S4="${GREEN}[✓]${NC}"
                verify_note=" ${GREEN}(${v_score} OK)${NC}"
            else
                S4="${YELLOW}[!]${NC}"
                verify_note=" ${YELLOW}(${v_score})${NC}"
            fi
        fi
    fi

    echo -e "${CYAN}======================================================================${NC}"
    echo -e "${CYAN}   УСТАНОВКА И НАСТРОЙКА FEDORA KDE ДЛЯ ACER NITRO V15-51             ${NC}"
    echo -e "${CYAN}======================================================================${NC}"
    echo -e "  Система       : Fedora ${fedora_rel} | Ядро: ${running_kver} | Питание: ${power_info}"
    if [[ "$running_kver" != "$latest_kver" ]]; then
        echo -e "  ${RED}[!] Загружено ядро ${running_kver}, установлено ${latest_kver} — требуется перезагрузка.${NC}"
    fi
    echo -e "  Диск и снимок : Свободно на /: ${free_root}${up_str:+ | Время работы: $up_str} | Снимок: ${snap_info}"
    echo -e "  Состояние     : ${gpu_status} | ${sense_status}"
    echo -e "${CYAN}----------------------------------------------------------------------${NC}"
    echo -e "  ${GREEN}1)${NC} ${S1} Этап 1: База, RPM Fusion, Btrfs Assistant, NVIDIA, sysctl, Wi-Fi"
    echo -e "  ${GREEN}2)${NC} ${S2} Этап 2: Кодеки, Steam, GameMode, nvgame, утилиты и терминал"
    echo -e "  ${GREEN}3)${NC} ${S3} Этап 3: Установка Div Acer Manager Max (DAMX — кулеры и батарея)"
    echo -e "  ${GREEN}4)${NC} ${S4} Этап 4: Диагностика и проверка системы (16 пунктов)${verify_note}"
    echo -e "  ${YELLOW}5)${NC}     Перезагрузить ноутбук (если отменили автотаймер)"
    echo -e "  ${RED}0)${NC}     Выход"
    echo -e "${CYAN}----------------------------------------------------------------------${NC}"
    echo -e "  Статусы: ${GREEN}[✓]${NC} готово   ${YELLOW}[!]${NC} замечания (проверьте Этап 4)   ${YELLOW}[↻]${NC} нужен ребут/перевход   [ ] не выполнено"
    echo -e "${CYAN}======================================================================${NC}"
    read -rp "Выберите пункт [0-5]: " choice </dev/tty || { echo ""; exit 0; }
    choice="${choice//[[:space:]]/}"

    case "$choice" in
        1)
            run_step "01_base_and_nvidia.sh" || echo -e "${YELLOW}[!] Этап 1 завершился с кодом $?.${NC}"
            wait_for_menu_return
            ;;
        2)
            run_step "02_software_and_env.sh" || echo -e "${YELLOW}[!] Этап 2 завершился с кодом $?.${NC}"
            wait_for_menu_return
            ;;
        3)
            run_step "03_install_damx.sh" || echo -e "${YELLOW}[!] Этап 3 завершился с кодом $?.${NC}"
            wait_for_menu_return
            ;;
        4)
            run_step "04_verify_setup.sh" || echo -e "${YELLOW}[!] Этап 4 завершился с кодом $?.${NC}"
            wait_for_menu_return
            ;;
        5)
            sudo -v </dev/tty 2>/dev/null || true
            reboot_with_countdown
            ;;
        0)
            echo -e "${GREEN}Выход и очистка временных файлов.${NC}"
            exit 0
            ;;
        *)
            echo -e "${RED}Неверный выбор. Введите число от 0 до 5.${NC}"
            sleep 1
            ;;
    esac
done