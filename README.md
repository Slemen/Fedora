# Чек-лист установки и настройки Fedora KDE (версия v60)

**Оборудование:** Acer Nitro V15-51  
*Внимание: скрипты созданы автором под собственные нужды и конкретное железо. Автор не несёт ответственности за последствия их использования.*

---

## Быстрый запуск на чистой системе

```bash
curl -fsSL https://raw.githubusercontent.com/Slemen/Fedora/main/install.sh -o /tmp/install.sh && bash /tmp/install.sh
```

---

## Этап 1: Базовая настройка, Btrfs Assistant, NVIDIA, Wi-Fi и udev (`01_base_and_nvidia.sh`)

- [ ] **1.1.** Настройка пакетного менеджера DNF5 (`/etc/dnf/dnf.conf`): `defaultyes=True`, `ip_resolve=4`.
- [ ] **1.2.** Подключение репозиториев RPM Fusion (Free и Nonfree) и `fedora-cisco-openh264`.
- [ ] **1.3.** Полное обновление системы, установка **Btrfs Assistant + Snapper** (`libdnf5-plugin-actions`), создание конфигурации `root`, включение `snapper-cleanup.timer` и настройка автоснимков при `dnf upgrade`.
- [ ] **1.4.** Установка графического стека (`akmod-nvidia`, CUDA, `vulkan-loader`, `intel-media-driver`).
- [ ] **1.5.** Ядерные и сетевые твики `sysctl` (`/etc/sysctl.d/99-nitro-tweaks.conf`) и Wi-Fi:
  - Сетевой планировщик `CAKE` + `BBR` (`net.core.default_qdisc = cake`, `net.ipv4.tcp_congestion_control = bbr`)
  - Отключение энергосбережения Wi-Fi (`/etc/NetworkManager/conf.d/wifi-powersave-off.conf`)
  - Оптимизация ZRAM и CPU: `vm.swappiness = 180`, `vm.vfs_cache_pressure = 50`, `vm.compaction_proactiveness = 0`, `kernel.nmi_watchdog = 0`
- [ ] **1.6.** Правила `udev` (`/etc/udev/rules.d/99-gaming-optimizations.rules`):
  - Доступ пользователя к драйверу синхронизации `ntsync` для Wine/Proton
  - Планировщик ввода-вывода `none` для NVMe SSD
- [ ] **1.7.** Ограничение размера логов `systemd-journald` до 150 МБ.
- [ ] **1.8.** Надёжная блокировка аппаратного таймера `iTCO_wdt` (`modprobe.d` + `grubby`).
- [ ] **1.9.** **Обязательная перезагрузка** (пункт 5 в меню) и создание первого эталонного снимка в **Btrfs Assistant** (вкладка Snapper → New).

---

## Этап 2: Кодеки, Steam, GameMode, nvgame, утилиты и терминал (`02_software_and_env.sh`)

- [ ] **2.1.** Замена `ffmpeg-free` на полный `ffmpeg`, установка кодеков GStreamer и драйвера `libva-nvidia-driver`.
- [ ] **2.2.** Установка чистого Steam, GameMode (с добавлением пользователя в группу `gamemode`), базовых утилит (`fish`, `git`, `kate`, `android-tools`, `unzip`) и словаря `hunspell-ru`.
- [ ] **2.3.** Настройка звука PipeWire (`min-quantum = 1024`), Wayland (`ELECTRON_OZONE_PLATFORM_HINT=auto`) и исключение каталога `~/.local/share/Steam` из индексатора файлов KDE Baloo.
- [ ] **2.4.** Создание враппера `/usr/local/bin/nvgame`:
  - Дискретная карта NVIDIA + `gamemoderun`
  - Кэш шейдеров NVIDIA (10 ГБ) и `DXVK_STATE_CACHE=1` без автоочистки
  - *Параметры запуска игры в Steam:* `nvgame %command%`
- [ ] **2.5.** Прямая установка Starship и шрифта JetBrainsMono Nerd Font (10pt, с выбором основного семейства шрифта) из официальных релизов GitHub (с проверкой целостности архивов и автоочисткой временных файлов), настройка Fish (алиасы `upd`, `clean`, `gpuinfo`; индикатор времени выполнения команд в минутах и секундах слева перед промптом), Konsole (профиль `Fish` + схема `Newbl1nk`) и Nano.
- [ ] **2.6.** **Обязательная перезагрузка** перед Этапом 3.

---

## Этап 3: Управление ноутбуком Acer Nitro V15-51 (`03_install_damx.sh`)

- [ ] **3.1.** Проверка совпадения загруженного ядра с последним установленным, очистка устаревших записей DKMS, установка `kernel-devel-$(uname -r)` и компиляция `linuwu_sense` (с патчем `strncpy` -> `strscpy` для совместимости со свежими ядрами).
- [ ] **3.2.** Поиск локального архива `DAMX-*.tar.xz` в `~/Документы` (или резервно в `~/Документы/damx-archives`), установка и перенос архива в `~/Документы/damx-archives` для последующей пересборки при обновлении ядра.
- [ ] **3.3.** Ручная привязка кнопки Nitro на команду `DAMX` в настройках KDE Plasma.

---

## Этап 4: Финальная диагностика (`04_verify_setup.sh`)

- [ ] **4.1.** Проверка всех 15 актуальных пунктов конфигурации (ожидаемый результат: `УСПЕШНО: 15 | ОШИБОК: 0`).
