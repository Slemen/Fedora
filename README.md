# Установка, настройка и шпаргалка команд для Fedora KDE

**Оборудование:** Acer Nitro V15-51 (Intel Core i5-13420H + NVIDIA GeForce RTX 3050 6 ГБ)

> [!CAUTION]
> **Внимание:** скрипты созданы автором под собственные нужды и конкретное железо. Автор не несёт ответственности за последствия их использования.

## Содержание

* [Быстрый запуск и порядок установки](#быстрый-запуск-и-порядок-установки)
* [Часть I. Чек-лист установки и настройки](#часть-i-чек-лист-установки-и-настройки)
  * [Этап 1: Базовая настройка, Btrfs Assistant, NVIDIA, Wi-Fi и udev (`01_base_and_nvidia.sh`)](#этап-1-базовая-настройка-btrfs-assistant-nvidia-wi-fi-и-udev-01_base_and_nvidiash)
  * [Этап 2: Кодеки, Steam, GameMode, MangoHud, nvgame, утилиты и терминал (`02_software_and_env.sh`)](#этап-2-кодеки-steam-gamemode-mangohud-nvgame-утилиты-и-терминал-02_software_and_envsh)
  * [Этап 3: Управление ноутбуком Acer Nitro V15-51 (`03_install_damx.sh`)](#этап-3-управление-ноутбуком-acer-nitro-v15-51-03_install_damxsh)
  * [Этап 4: Финальная диагностика (`04_verify_setup.sh`)](#этап-4-финальная-диагностика-04_verify_setupsh)
* [Часть II. Шпаргалка полезных команд](#часть-ii-шпаргалка-полезных-команд)
  * [1. Игры и Steam (NVIDIA + GameMode + MangoHud)](#1-игры-и-steam-nvidia--gamemode--mangohud)
  * [2. Управление ноутбуком (Div Acer Manager Max — DAMX)](#2-управление-ноутбуком-div-acer-manager-max--damx)
  * [3. Снимки системы Btrfs (Btrfs Assistant + Snapper)](#3-снимки-системы-btrfs-btrfs-assistant--snapper)
  * [4. Обслуживание системы, ядро и алиасы Fish](#4-обслуживание-системы-ядро-и-алиасы-fish)
  * [5. Подключение Android-устройств (ADB)](#5-подключение-android-устройств-adb)
  * [6. Накопитель NVMe SSD и файловая система Btrfs](#6-накопитель-nvme-ssd-и-файловая-система-btrfs)
  * [7. Сеть и ядерные оптимизации](#7-сеть-и-ядерные-оптимизации)
  * [8. Работа с репозиторием GitHub (`Slemen/Fedora`)](#8-работа-с-репозиторием-github-slemenfedora)

## Быстрый запуск и порядок установки

Заранее обновлять систему вручную перед запуском скриптов не обязательно: Этап 1 сам настроит DNF5, переключит зеркала на регион `eu`, подключит RPM Fusion и выполнит полное обновление с перезагрузкой. Скачивать архив `DAMX-*.tar.xz` из раздела *Releases* репозитория `PXDiv/Div-Acer-Manager-Max` заранее **не обязательно** — скрипт Этапа 3 скачает его автоматически через GitHub API (ручное сохранение в `~/Документы` или `~/Documents` требуется только при проблемах с сетью или исчерпании лимита запросов GitHub API).

### Правильный пошаговый порядок на чистой Fedora KDE

1. **Подготовка после установки ОС**
   * Отключите **Secure Boot** в BIOS/UEFI (иначе ядро не загрузит модули `nvidia` и `linuwu_sense`).
   * Подключите ноутбук к блоку питания и интернету.

2. **Этап 1 — база, обновление, Snapper и драйвер NVIDIA**
   * Откройте **Konsole** от имени обычного пользователя (не `root`) и выполните:
     ```bash
     curl -fsSL https://raw.githubusercontent.com/Slemen/Fedora/refs/heads/main/install.sh -o /tmp/install.sh && bash /tmp/install.sh
     ```
   * Выберите пункт **1** — скрипт настроит DNF5 и зеркала (`country=eu`), обновит систему, настроит Snapper, соберёт модуль NVIDIA для нового ядра и предложит перезагрузку.

3. **Перезагрузка и эталонный снимок**
   * Перезагрузите ноутбук по таймеру (или через пункт **5** меню).
   * После входа в систему откройте **Btrfs Assistant → Snapper → New** и создайте первый чистый снимок.

4. **Этап 2 — кодеки, Steam, MangoHud, `nvgame`, Fish и Konsole**
   * Запустите локальное меню:
     ```bash
     bash ~/Документы/Fedora/install.sh
     ```
     *(или `~/Documents/Fedora/install.sh`)*
   * Выберите пункт **2** — после завершения скрипт запустит 15-секундный таймер перезагрузки (отменяется вводом `N`).

5. **Этап 3 — Div Acer Manager Max (`DAMX` — кулеры и батарея)**
   * Снова запустите `bash ~/Документы/Fedora/install.sh` (или `~/Documents/Fedora/install.sh`), выберите пункт **3** — после завершения скрипт запустит 15-секундный таймер перезагрузки (отменяется вводом `N`).
   * После входа при необходимости назначьте клавишу **Nitro** на команду `DAMX` в настройках KDE.

6. **Этап 4 — финальная диагностика**
   * После последней перезагрузки запустите `bash ~/Документы/Fedora/install.sh` и выберите пункт **4**, чтобы убедиться, что все 16 проверок имеют статус `[ OK ]` (`УСПЕШНО: 16 | ОШИБОК: 0`).

## Часть I. Чек-лист установки и настройки

### Этап 1: Базовая настройка, Btrfs Assistant, NVIDIA, Wi-Fi и udev (`01_base_and_nvidia.sh`)

*Логика: подготовка сети и репозиториев → региональные настройки → полное обновление и настройка снимков → сборка драйверов видеокарты → низкоуровневые оптимизации ядра, устройств и логов → перезагрузка.*

* [ ] **1.1. Проверка сети и настройка DNF5:** проверка доступности `fedoraproject.org` и оптимизация `/etc/dnf/dnf.conf` (`[main]`, `defaultyes=True`, `ip_resolve=4`, `max_parallel_downloads=5`).
* [ ] **1.2. Подключение репозиториев:** активация RPM Fusion (Free и Nonfree), метаданных AppStream (`rpmfusion-free-appstream-data`, `rpmfusion-nonfree-appstream-data` для KDE Discover) и `fedora-cisco-openh264`.
* [ ] **1.3. Локаль и часовой пояс:** настройка `LANG=ru_RU.UTF-8` и `uk_UA.UTF-8` для числовых и денежных форматов (с очисткой `LC_TIME=` из `/etc/locale.conf` и записью `~/.config/plasma-localerc` без `LC_TIME`), установка часового пояса `Europe/Kyiv`. При ручном добавлении `LC_TIME=ru_RU.UTF-8` в `/etc/locale.conf` или `~/.config/plasma-localerc` проверка №16 в `04_verify_setup.sh` остаётся `[ OK ]` (любое другое значение `LC_TIME` — `[FAIL]`).
* [ ] **1.4. Обновление системы и Btrfs Assistant + Snapper:** полное обновление пакетов, установка `btrfs-assistant`, `snapper` и `libdnf5-plugin-actions`, создание конфигурации `root` (`SYNC_ACL=yes`, `TIMELINE_CREATE="no"`, `NUMBER_CLEANUP="yes"`, `NUMBER_LIMIT="10"`, `NUMBER_LIMIT_IMPORTANT="5"`, `EMPTY_PRE_POST_CLEANUP="yes"`, `restorecon -F /.snapshots`), безопасное добавление пользователя в `ALLOW_USERS`, включение таймера `snapper-cleanup.timer` (и отключение почасового `snapper-timeline.timer`), а также настройка автоснимков при `dnf upgrade` через `/usr/local/bin/dnf-snapper-{pre,post}` и `/etc/dnf/libdnf5-plugins/actions.d/snapper.actions`.
* [ ] **1.5. Графический стек NVIDIA и Intel:** установка `kernel-devel`, `akmod-nvidia` (с защитой `dnf mark user akmod-nvidia` от `autoremove`), CUDA, 32-битных библиотек `xorg-x11-drv-nvidia-libs.i686`, `vulkan-loader` (`x86_64` и `i686`), `mesa-vulkan-drivers.i686`, `vulkan-tools`, `mesa-demos`, `intel-media-driver` (и опционально `intel-vpl-gpu-rt` при наличии в репозитории); запуск и контроль сборки модуля через `akmods` для целевого ядра с индикатором прогресса, проверкой логов ошибок (`weak-updates` и `akmods.log`), выводом хвоста лога при сбоях и замером времени шага.
* [ ] **1.6. Ядерные и сетевые оптимизации (`sysctl`, модули, Wi-Fi):**
  * Запись параметров в `/etc/sysctl.d/99-nitro-tweaks.conf`: сетевой планировщик CAKE + BBR (`net.core.default_qdisc = cake`, `net.ipv4.tcp_congestion_control = bbr`), оптимизация памяти, ZRAM и CPU (`vm.swappiness = 180`, `vm.max_map_count = 2147483642`, `vm.vfs_cache_pressure = 50`, `vm.compaction_proactiveness = 0`, `kernel.nmi_watchdog = 0`, `kernel.split_lock_mitigate = 0`).
  * Автозагрузка модулей `tcp_bbr`, `sch_cake` и `ntsync` через `/etc/modules-load.d/` (с пояснением о совместимости с Fedora 45+).
  * Отключение энергосбережения Wi-Fi в `/etc/NetworkManager/conf.d/wifi-powersave-off.conf`.
* [ ] **1.7. Правила udev (`/etc/udev/rules.d/99-gaming-optimizations.rules`):** предоставление пользовательского доступа к устройству синхронизации `/dev/ntsync` для Wine/Proton.
* [ ] **1.8. Системное обслуживание и журналы:** ограничение размера логов `systemd-journald` до 150 МБ и надёжная блокировка аппаратного таймера `iTCO_wdt` (через `modprobe.d`, немедленную выгрузку модуля и `grubby`).
* [ ] **1.9. Перезагрузка и первый снимок:** автоматическая перезагрузка через 15 секунд (или вручную через пункт 5 меню) и создание первого эталонного снимка в **Btrfs Assistant (вкладка Snapper → New)**.

### Этап 2: Кодеки, Steam, GameMode, MangoHud, nvgame, утилиты и терминал (`02_software_and_env.sh`)

*Логика: мультимедиа и драйверы ускорения → игровой и базовый софт → настройка подсистем (Flathub, PipeWire, Baloo, MangoHud) → игровой враппер → настройка оболочки и терминала → перезагрузка.*

* [ ] **2.1. Проверка сети и мультимедиа-стек:** проверка доступности `fedoraproject.org`, замена `ffmpeg-free` на полный `ffmpeg` (с `--setopt=allow_vendor_change=1`, обязательным для DNF5 в Fedora 45; если `ffmpeg` уже установлен — шаг пропускается), установка кодеков GStreamer, Bluetooth-кодеков (`libfreeaptx`, `libldac`, `fdk-aac`) и драйвера аппаратного декодирования `libva-nvidia-driver` (с fallback на `nvidia-vaapi-driver` и замером времени шага).
* [ ] **2.2. Игровой софт, утилиты и локальный репозиторий:** установка `steam` (с созданием пользовательского ярлыка `~/.local/share/applications/steam.desktop` с `PrefersNonDefaultGPU=false` и обновлением кэша `kbuildsycoca6`), `gamemode` и `mangohud` (включая 32-битные `gamemode.i686` и `mangohud.i686`, с добавлением пользователя в группу `gamemode`), базовых утилит (`fish`, `kate`, `android-tools`), словаря `hunspell-ru`, автоклонирование репозитория в `~/Документы/Fedora` (или `~/Documents/Fedora`) при его отсутствии и замер времени шага.
* [ ] **2.3. Подсистемы рабочего стола, звука и MangoHud:** подключение системного репозитория Flathub, настройка частоты дискретизации PipeWire (`default.clock.rate = 48000` на динамическом буфере без принудительного `min-quantum`), исключение каталога `~/.local/share/Steam` из индексатора KDE Baloo (внутри секции `[General]` с сохранением уже исключённых папок и перезапуском `kde-baloo.service`) и создание `~/.config/MangoHud/MangoHud.conf` (включает `no_display`, `toggle_hud=Shift_R+F12`, `gamemode`, FPS, время кадра и температуры).
* [ ] **2.4. Игровой враппер `/usr/local/bin/nvgame`:** создание скрипта (с проверкой аргументов, поддержкой `mangohud` + `gamemoderun` и защитой от запуска от `root`) для запуска игр на дискретной NVIDIA с `DXVK_ENABLE_NVAPI=1` / `PROTON_ENABLE_NVAPI=1`, кэшем шейдеров до 10 ГБ в `~/.cache/nvidia/GLCache` и DXVK state cache в `~/.cache/dxvk` без автоочистки. Параметры запуска в Steam: `nvgame %command%` (игра запускается с чистым экраном, а **Правый Shift + F12** включает и скрывает оверлей с FPS и `GAMEMODE ON`; при необходимости полного отключения MangoHud — `NVGAME_NO_HUD=1 nvgame %command%`).
* [ ] **2.5. Терминал, оболочка Fish и редакторы:** прямая установка Starship и шрифта JetBrainsMono Nerd Font (10 pt) из официальных релизов GitHub (с проверкой целостности архивов и автоочисткой временных файлов), настройка Fish (алиасы `upd`, `clean`, `gpuinfo`; индикатор времени выполнения команд в минутах и секундах слева перед промптом), смена оболочки пользователя на `/usr/bin/fish` через `usermod`, настройка Konsole (профиль Fish + цветовая схема `Newbl1nk`), Nano и замер времени шага.
* [ ] **2.6. Перезагрузка:** 15-секундный таймер по завершении этапа (или пункт 5 меню) перед переходом к Этапу 3.

### Этап 3: Управление ноутбуком Acer Nitro V15-51 (`03_install_damx.sh`)

*Логика: сверка ядра и подготовка заголовков → получение архива DAMX → сборка модуля ядра и установка службы автопересборки → ручная привязка кнопки и перезагрузка.*

* [ ] **3.1. Проверка ядра, очистка старых записей DKMS и установка заголовков ядра:** сверка загруженного ядра (`uname -r`) со старшим установленным, очистка устаревших записей DKMS и установка `kernel-devel` (с проверкой конкретной версии ядра и fallback на актуальный пакет).
* [ ] **3.2. Получение релиза DAMX:** поиск локального архива `DAMX-*.tar.xz` в `~/Документы` или `~/Documents` (исключая `damx-archives`); при его отсутствии — загрузка свежего релиза через GitHub API, а при недоступности API или ошибке загрузки — резервный поиск в `damx-archives` (либо вывод ручной инструкции).
* [ ] **3.3. Сборка `linuwu_sense` и установка DAMX:** компиляция модуля `linuwu_sense` (с автоматическим применением патча `strncpy -> strscpy` только в случае, если пробная сборка для свежего ядра не удалась), установка DAMX, сохранение исходников в `/usr/src/linuwu-sense`, создание `/usr/local/libexec`, включение `linuwu-sense-rebuild.service` (`Before=damx-daemon.service`, проверка модуля через `modinfo`) для автопересборки при обновлении ядра, архивирование установочного пакета в `damx-archives` и замер времени шага `[3/3]`.
* [ ] **3.4. Настройка горячей клавиши и перезагрузка:** ручная привязка кнопки **Nitro** на команду `DAMX` в настройках KDE Plasma и перезагрузка по 15-секундному таймеру (или через пункт 5 меню) перед финальной диагностикой.

### Этап 4: Финальная диагностика (`04_verify_setup.sh`)

*Логика: запуск от обычного пользователя → проверка актуальности ядра → аудит 16 пунктов конфигурации с сохранением статуса → вывод аппаратной сводки.*

* [ ] **4.1. Проверка среды запуска и ядра:** скрипт запускается строго от обычного пользователя (не `root` и не `sudo bash` без `SUDO_USER`), запрашивает `sudo` для чтения конфигурации Snapper и сверяет текущее ядро (`uname -r`) со старшим установленным пакетом `kernel-core` (при расхождении выводит предупреждение о необходимости перезагрузки).
* [ ] **4.2. Аудит 16 пунктов конфигурации:** проверка `ALLOW_USERS` и работоспособности хука DNF5 (`libdnf5-plugin-actions`, `snapper.actions`, `dnf-snapper-{pre,post}`), режимов энергосбережения RTD3 для RTX 3050, параметров `vm.max_map_count`, конфига `MangoHud.conf` и враппера `nvgame`, службы автопересборки `linuwu_sense` и регистронезависимая проверка локалей `ru_RU` / `uk_UA` (проверка 13 принимает любой размер шрифта JetBrainsMono Nerd Font; проверка 16 допускает `LC_TIME=ru_RU.UTF-8` в `/etc/locale.conf` и `plasma-localerc`). Ожидаемый результат: `УСПЕШНО: 16 | ОШИБОК: 0`.
* [ ] **4.3. Сохранение статуса и аппаратная сводка:** запись результата в `~/.cache/fedora_verify_last.status` для индикатора в меню и вывод сводки оборудования (чтение статуса RTD3 строго до вызова `nvidia-smi`, данные видеокарты, ZRAM и модуля `linuwu_sense`).

## Часть II. Шпаргалка полезных команд

### 1. Игры и Steam (NVIDIA + GameMode + MangoHud)

* **Запуск игры на дискретной NVIDIA с GameMode, MangoHud (`no_display`) и кэшем шейдеров 10 ГБ** *(Параметры запуска в Steam)*:
  ```text
  nvgame %command%
  ```
  *(Экран при старте чистый; **Правый Shift + F12** включает/скрывает оверлей с FPS, температурами и **`GAMEMODE ON`**. Для полного отключения MangoHud в конкретной игре: `NVGAME_NO_HUD=1 nvgame %command%`.)*

* **Проверка активности GameMode** *(выполнять при запущенной игре)*:
  ```bash
  gamemoded -s
  ```
  *(Ожидаемый ответ: `gamemode is active`)*

* **Проверка загрузки видеокарты NVIDIA и списка запущенных игр:**
  ```bash
  gpuinfo
  ```
  *(Алиас для `nvidia-smi`)*

### 2. Управление ноутбуком (Div Acer Manager Max — DAMX)

* **Запуск графического интерфейса управления кулерами и батареей:**
  ```bash
  DAMX
  ```

* **Проверка статуса фоновой службы DAMX, сервиса автопересборки и модуля ядра `linuwu_sense`:**
  ```bash
  systemctl status damx-daemon.service linuwu-sense-rebuild.service
  lsmod | grep linuwu_sense
  ```
  *(Примечание: в `systemctl list-unit-files` для `damx-daemon.service` в столбце `PRESET` может отображаться `disabled`, но при штатной работе служба активна (`active (running)`). Служба `linuwu-sense-rebuild.service` имеет тип `oneshot` без `RemainAfterExit=yes`, поэтому после успешной отработки на старте системы её статус `inactive (dead)` является нормой.)*

### 3. Снимки системы Btrfs (Btrfs Assistant + Snapper)

* **Запуск графического интерфейса управления снимками и подразделами Btrfs:**
  ```bash
  sudo btrfs-assistant
  ```

* **Просмотр списка созданных снимков в терминале:**
  ```bash
  sudo snapper -c root list
  ```

* **Создание ручного снимка перед экспериментами:**
  ```bash
  sudo snapper -c root create -d "Перед настройкой"
  ```

* **Проверка работы автоснимков DNF5** *(выполнять после любого `dnf install` или `dnf upgrade`)*:
  ```bash
  sudo snapper -c root list | tail -4
  ```
  *(Ожидаемо: две новые строки с типом `pre` и `post` и описанием `dnf transaction`.)*

### 4. Обслуживание системы, ядро и алиасы Fish

* **Полное обновление системы (DNF + репозитории + автоснимок Snapper):**
  ```bash
  upd
  ```
  *(Алиас для `sudo dnf upgrade -y --refresh`)*

* **Очистка неиспользуемых пакетов и кэша DNF:**
  ```bash
  clean
  ```
  *(Алиас для `sudo dnf autoremove -y && sudo dnf clean all`)*

* **Проверка упавших системных служб:**
  ```bash
  systemctl --failed
  ```

* **Проверка совпадения загруженного ядра со старшим установленным:**
  ```bash
  uname -r && rpm -q kernel-core --last | head -n 1
  ```

### 5. Подключение Android-устройств (ADB)

* **Проверка подключённого планшета/смартфона по USB** *(с включённой отладкой по USB)*:
  ```bash
  adb devices
  ```

* **Перезагрузка устройства в режим загрузчика (Bootloader / Fastboot):**
  ```bash
  adb reboot bootloader
  ```

### 6. Накопитель NVMe SSD и файловая система Btrfs

* **Проверка параметров монтирования разделов** *(по умолчанию `relatime,compress=zstd:1`)*:
  ```bash
  findmnt -t btrfs -o TARGET,OPTIONS
  ```

* **Ручной запуск очистки блоков SSD (TRIM):**
  ```bash
  sudo fstrim -av
  ```

* **Проверка занимаемого места системными логами `journald` (лимит 150 МБ):**
  ```bash
  journalctl --disk-usage
  ```

### 7. Сеть и ядерные оптимизации

* **Проверка сетевого планировщика CAKE и алгоритма BBR:**
  ```bash
  sysctl net.core.default_qdisc net.ipv4.tcp_congestion_control
  ```

* **Проверка работы драйвера синхронизации `ntsync` для Wine/Proton:**
  ```bash
  ls -la /dev/ntsync
  ```

* **Проверка сжатой оперативной памяти ZRAM:**
  ```bash
  zramctl
  ```

### 8. Работа с репозиторием GitHub (`Slemen/Fedora`)

* **Быстрый запуск меню установки на чистой системе:**
  ```bash
  curl -fsSL https://raw.githubusercontent.com/Slemen/Fedora/refs/heads/main/install.sh -o /tmp/install.sh && bash /tmp/install.sh
  ```

* **Отправка обновлений из локальной папки `~/Документы/Fedora` на GitHub:**
  ```bash
  cd ~/Документы/Fedora
  git status
  git add .
  git commit -m "Update scripts"
  git push origin main
  ```