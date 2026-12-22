# Установка, настройка и шпаргалка команд для Fedora KDE

**Оборудование:** Acer Nitro V15-51 (Intel Core i5-13420H + NVIDIA GeForce RTX 3050 6 ГБ)

> [!CAUTION]
> **Внимание:** скрипты созданы автором под собственные нужды и конкретное железо. Автор не несёт ответственности за последствия их использования.

## Содержание

* [Архитектура репозитория](#архитектура-репозитория)
* [Быстрый запуск и порядок установки](#быстрый-запуск-и-порядок-установки)
* [Часть I. Чек-лист установки и настройки (`setup.sh` и `verify.sh`)](#часть-i-чек-лист-установки-и-настройки-setupsh-и-verifysh)
  * [Этап 1: Базовая настройка, Snapper, NVIDIA + Power, Wi-Fi и udev (`setup.sh --step1`)](#этап-1-базовая-настройка-snapper-nvidia--power-wi-fi-и-udev-setupsh---step1)
  * [Этап 2: Кодеки, Steam, MangoHud, nvgame и терминал (`setup.sh --step2`)](#этап-2-кодеки-steam-mangohud-nvgame-и-терминал-setupsh---step2)
  * [Этап 3: Управление ноутбуком Acer Nitro V15-51 (`setup.sh --step3`)](#этап-3-управление-ноутбуком-acer-nitro-v15-51-setupsh---step3)
  * [Этап 4: Финальная диагностика (`verify.sh`)](#этап-4-финальная-диагностика-verifysh)
* [Часть II. Шпаргалка полезных команд](#часть-ii-шпаргалка-полезных-команд)
  * [1. Игры, мониторинг GPU и Steam (NVIDIA + MangoHud)](#1-игры-мониторинг-gpu-и-steam-nvidia--mangohud)
  * [2. Управление ноутбуком (Div Acer Manager Max — DAMX)](#2-управление-ноутбуком-div-acer-manager-max--damx)
  * [3. Снимки системы Btrfs (Btrfs Assistant + Snapper)](#3-снимки-системы-btrfs-btrfs-assistant--snapper)
  * [4. Обслуживание системы, ядро и алиасы Fish](#4-обслуживание-системы-ядро-и-алиасы-fish)
  * [5. Подключение Android-устройств (ADB)](#5-подключение-android-устройств-adb)
  * [6. Накопитель NVMe SSD и файловая система Btrfs](#6-накопитель-nvme-ssd-и-файловая-система-btrfs)
  * [7. Сеть и ядерные оптимизации](#7-сеть-и-ядерные-оптимизации)
  * [8. Работа с репозиторием GitHub (`Slemen/Fedora`)](#8-работа-с-репозиторием-github-slemenfedora)
* [Часть III. Известные особенности и откат системы](#часть-iii-известные-особенности-и-откат-системы)
  * [1. Ограничения и особенности железа](#1-ограничения-и-особенности-железа)
  * [2. Откат изменений и восстановление системы](#2-откат-изменений-и-восстановление-системы)

## Архитектура репозитория

Проект объединён в два самодостаточных исполняемых файла (в Git зафиксированы права `100755`):

* **`setup.sh`** — единый интерактивный установщик и меню настройки без рамок с тонкими разделителями `─` и приглушённым `DIM`-оформлением: показывает ядро, диск, Snapper, живую версию драйвера и статус сна GPU (читаются из sysfs без пробуждения RTX 3050), DAMX, питание, прогресс (`■■■■ 4/4`), итоговый статус (`Система готова` / `Нужна перезагрузка` / `Есть замечания`) и шпаргалку хоткеев. Поддерживает как меню (`1`–`6`), так и изолированный вызов этапов (`--step1`, `--step2`, `--step3`, `--step1-2`). В конце каждого этапа выводит итоговую сводку и предупреждение о необходимости перезагрузки (без принудительного таймера, что исключает сбои сессии KDE Wayland при выходе).
* **`verify.sh`** — автономный скрипт диагностики из 16 проверок в едином стиле оформления (`─`) с детализацией причин сбоя, проверкой статуса Secure Boot, сохранением результата в `~/.cache/fedora_verify_last.status` (возвращает код выхода `0` при `16/16 [ OK ]`) и расширенной сводкой оборудования (ФС и `fstrim.timer`, NVMe, GPU/RTD3 + реальный статус сна `[suspended]`, ZRAM, Wi-Fi, профиль питания, Secure Boot и DAMX).

## Быстрый запуск и порядок установки

Заранее обновлять систему вручную перед запуском скриптов не обязательно: Этап 1 сам настроит DNF5 (`defaultyes`, IPv4, 5 потоков), подключит RPM Fusion и выполнит полное обновление. Скачивать архив `DAMX-*.tar.xz` из раздела *Releases* репозитория `PXDiv/Div-Acer-Manager-Max` заранее **не обязательно** — скрипт Этапа 3 скачает его автоматически через GitHub API (ручное сохранение в `~/Документы` или `~/Documents` требуется только при проблемах с сетью или исчерпании лимита запросов GitHub API).

### Правильный пошаговый порядок на чистой Fedora KDE

1. **Подготовка после установки ОС**
   * Отключите **Secure Boot** в BIOS/UEFI (иначе ядро заблокирует неподписанные модули `nvidia` и `linuwu_sense`).
   * Подключите ноутбук к блоку питания и интернету.

2. **Этап 1 — база, обновление, Snapper и драйвер NVIDIA**
   * Откройте **Konsole** от имени обычного пользователя (не `root`) и выполните:

     ```bash
     curl -fsSL "https://raw.githubusercontent.com/Slemen/Fedora/main/setup.sh?t=$(date +%s)" -o /tmp/setup.sh && bash /tmp/setup.sh
     ```

   * Выберите пункт **1** (или пункт **5** *«База + Софт»*, который выполнит Этапы 1+2 подряд, но остановится перед Этапом 2, если обновилось ядро). Скрипт настроит DNF5, обновит систему, настроит Snapper и `fstrim.timer`, склонирует репозиторий в `~/Документы/Fedora`, соберёт модуль NVIDIA для нового ядра, выведет сводку и попросит перезагрузиться.

3. **Перезагрузка и эталонный снимок**
   * Перезагрузите ноутбук через меню KDE (*Пуск → Перезагрузка*) или пункт **6** меню.
   * После входа в систему откройте **Btrfs Assistant → Snapper → New** и создайте первый чистый снимок.

4. **Этап 2 — кодеки, Steam, MangoHud, `nvgame`, Fish и Konsole**
   * Запустите локальное меню:

     ```bash
     bash ~/Документы/Fedora/setup.sh
     ```

     *(или `~/Documents/Fedora/setup.sh`)*

   * Выберите пункт **2** — после завершения просмотрите сводку, вернитесь в меню и перезагрузите ноутбук.

5. **Этап 3 — Div Acer Manager Max (`DAMX` — кулеры и батарея)**
   * Снова запустите `bash ~/Документы/Fedora/setup.sh`, выберите пункт **3** — после завершения перезагрузите ноутбук для активации модуля `linuwu_sense`.
   * После входа при необходимости назначьте клавишу **Nitro** на команду `/usr/bin/DAMX` в настройках KDE.

6. **Этап 4 — финальная диагностика**
   * После последней перезагрузки запустите `bash ~/Документы/Fedora/setup.sh` и выберите пункт **4** (или выполните `bash ~/Документы/Fedora/verify.sh` напрямую), чтобы убедиться, что все 16 проверок имеют статус `[ OK ]` (`УСПЕШНО: 16 | ОШИБОК: 0`).

## Часть I. Чек-лист установки и настройки (`setup.sh` и `verify.sh`)

### Этап 1: Базовая настройка, Snapper, NVIDIA + Power, Wi-Fi и udev (`setup.sh --step1`)

*Логика: проверка Secure Boot, сети и места на диске → настройка DNF5 → подключение RPM Fusion → локаль, обновление, клонирование репозитория, Snapper и `fstrim.timer` → сборка драйверов NVIDIA и служб питания → ядерные оптимизации и udev → сводка и запрос перезагрузки.*

* [ ] **1.1. Проверка Secure Boot, сети, диска и настройка DNF5:** вывод предупреждения при включённом Secure Boot, проверка доступности `fedoraproject.org` (с трёхкратным повтором), проверка свободного места на `/` (не менее 3 ГБ; для режима `--step1-2` — не менее 5 ГБ), оптимизация `[main]` в DNF5 (`defaultyes=True`, `ip_resolve=4`, `max_parallel_downloads=5`) со стандартным автоматическим выбором ближайших зеркал Fedora и RPM Fusion.
* [ ] **1.2. Подключение репозиториев:** активация RPM Fusion (Free и Nonfree), метаданных AppStream (`rpmfusion-free-appstream-data`, `rpmfusion-nonfree-appstream-data` для KDE Discover) и `fedora-cisco-openh264`.
* [ ] **1.3. Локаль и часовой пояс:** установка `glibc-langpack-uk` и `glibc-langpack-ru`, настройка `LANG=ru_RU.UTF-8` и `uk_UA.UTF-8` для числовых и денежных форматов (с очисткой `LC_TIME=` из `/etc/locale.conf` и записью `~/.config/plasma-localerc` без `LC_TIME` с сохранением резервной копии `.pre-nitro.bak`), установка часового пояса `Europe/Kyiv`.
* [ ] **1.4. Обновление системы, репозиторий, Btrfs Assistant + Snapper и TRIM:** полное обновление пакетов, установка `btrfs-assistant`, `snapper`, `libdnf5-plugin-actions` и `git`; быстрое автоклонирование репозитория (`--depth=1`) в `~/Документы/Fedora` (или `~/Documents/Fedora`); создание конфигурации `root` (`SYNC_ACL=yes`, `TIMELINE_CREATE=no`, `NUMBER_CLEANUP=yes`, `NUMBER_LIMIT=10`, `NUMBER_LIMIT_IMPORTANT=5`, `EMPTY_PRE_POST_CLEANUP=yes`, `restorecon -F /.snapshots`), безопасное слияние пользователя в `ALLOW_USERS`, включение `snapper-cleanup.timer` и `fstrim.timer` (и отключение `snapper-timeline.timer`), а также настройка автоснимков при транзакциях DNF5 через `/usr/local/bin/dnf-snapper-{pre,post}` и `/etc/dnf/libdnf5-plugins/actions.d/snapper.actions`.
* [ ] **1.5. Графический стек NVIDIA, управление питанием и Intel:** установка `kernel-devel`, `akmod-nvidia` (с защитой `dnf mark user akmod-nvidia` от `autoremove`), пакета управления питанием/сном `xorg-x11-drv-nvidia-power` (с включением служб `nvidia-suspend`, `nvidia-hibernate`, `nvidia-resume` и `nvidia-powerd.service` для Dynamic Boost с drop-in `SuccessExitStatus=1` — защита от ложного `failed` на железе без поддержки Dynamic Boost), CUDA, 32-битных библиотек `xorg-x11-drv-nvidia-libs.i686`, `vulkan-loader` (`x86_64` и `i686`), `mesa-vulkan-drivers.i686`, `vulkan-tools`, `mesa-demos`, `intel-media-driver` (и опционально `intel-vpl-gpu-rt`); контроль сборки модуля через `akmods` с плавным анимированным спиннером, посекундным таймером, логированием в `nitro-build-<kver>.log` и остановкой при ошибке или таймауте 240 сек.
* [ ] **1.6. Ядерные и сетевые оптимизации (`sysctl`, модули, Wi-Fi):**
  * Запись параметров в `/etc/sysctl.d/99-nitro-tweaks.conf`: сетевой планировщик CAKE + BBR (`net.core.default_qdisc = cake`, `net.ipv4.tcp_congestion_control = bbr`), оптимизация памяти, ZRAM и CPU (`vm.swappiness = 180`, `vm.max_map_count = 2147483642`, `vm.vfs_cache_pressure = 50`, `vm.compaction_proactiveness = 0`, `kernel.nmi_watchdog = 0`, `kernel.split_lock_mitigate = 0`).
  * Автозагрузка модулей `tcp_bbr`, `sch_cake` и `ntsync` через `/etc/modules-load.d/` и немедленная подгрузка через `modprobe -a`.
  * Отключение энергосбережения Wi-Fi в `/etc/NetworkManager/conf.d/wifi-powersave-off.conf` (`wifi.powersave = 2`; применяется после перезагрузки этапа, без обрыва соединения во время установки).
* [ ] **1.7. Правила udev (`/etc/udev/rules.d/99-gaming-optimizations.rules`):** `KERNEL=="ntsync", MODE="0666"` — прямой пользовательский доступ к устройству синхронизации `/dev/ntsync` для Wine/Proton без прав `root`.
* [ ] **1.8. Системное обслуживание и журналы:** ограничение размера логов `systemd-journald` до 150 МБ (`RuntimeMaxUse=50M`) и надёжная блокировка аппаратного таймера `iTCO_wdt` (через `modprobe.d`, выгрузку модуля и очистку старого следа `iTCO_wdt` из аргументов ядра через `grubby --remove-args`, с сохранением `modprobe.blacklist=nouveau,nova_core`).
* [ ] **1.9. Сводка, ручная перезагрузка и первый снимок:** вывод итоговой сводки этапа (версия драйвера, `BBR+CAKE`, путь к репо и статус Snapper), уведомление о необходимости перезагрузки и создание первого эталонного снимка в **Btrfs Assistant (вкладка Snapper → New)**.

### Этап 2: Кодеки, Steam, MangoHud, nvgame и терминал (`setup.sh --step2`)

*Логика: проверка сети и RPM Fusion → мультимедиа и VA-API → игровой и базовый софт → настройка подсистем (Flathub, Wayland, PipeWire, Baloo, MangoHud) → игровой враппер → настройка оболочки и терминала → сводка и запрос перезагрузки.*

* [ ] **2.1. Мультимедиа-стек:** замена `ffmpeg-free` на полный `ffmpeg` (с `--setopt=allow_vendor_change=1`; если `ffmpeg` уже установлен — шаг пропускается), установка кодеков GStreamer (`gstreamer1-plugins-bad-freeworld`, `gstreamer1-plugins-ugly`, `gstreamer1-plugin-libav`), Bluetooth-кодеков (`libfreeaptx`, `libldac`, `fdk-aac`) и драйвера аппаратного декодирования `libva-nvidia-driver` (с fallback на `nvidia-vaapi-driver`).
* [ ] **2.2. Игровой софт, превью и утилиты:** установка `steam` (с созданием пользовательского ярлыка `~/.local/share/applications/steam.desktop` с `PrefersNonDefaultGPU=false` и обновлением кэша `kbuildsycoca6`, если файл ещё не существует — пользовательский оверлей не перезаписывается) и `mangohud` (включая 32-битный `mangohud.i686`), превью для Dolphin (`ffmpegthumbs`, `kdegraphics-thumbnailers`), базовых утилит (`fish`, `kate`, `android-tools`, `unzip`, `gh`, `nano-default-editor`/`nano`), словаря `hunspell-ru` и проверка наличия локального репозитория.
* [ ] **2.3. Подсистемы рабочего стола, Wayland, звука и MangoHud:** подключение системного репозитория Flathub, включение нативного Wayland для Electron-приложений (`~/.config/environment.d/wayland.conf` с `ELECTRON_OZONE_PLATFORM_HINT=auto`), настройка частоты дискретизации PipeWire (`default.clock.rate = 48000`), исключение каталога `~/.local/share/Steam/` из индексатора KDE Baloo (внутри секции `[General]` файла `baloofilerc` с сохранением уже исключённых папок и перезапуском через `balooctl6 disable` / `enable`) и создание конфигурации `~/.config/MangoHud/MangoHud.conf` (оверлей скрыт при старте через `no_display`, вызывается клавишами **Правый Shift + F12**, отображает FPS, время кадра, температуры GPU/CPU, VRAM/RAM, драйвер Vulkan и Wine/Proton).
* [ ] **2.4. Игровой враппер `/usr/local/bin/nvgame`:** создание скрипта (с проверкой аргументов, защитой от запуска от `root` и запуском через `mangohud`, с возможностью отключить HUD через `NVGAME_NO_HUD=1`) для запуска игр на дискретной NVIDIA (`__VK_LAYER_NV_optimus=NVIDIA_only`, `DXVK_ENABLE_NVAPI=1`, `PROTON_ENABLE_NVAPI=1`) с кэшем шейдеров до 10 ГБ для NVIDIA (`~/.cache/nvidia/GLCache`), Mesa (`MESA_SHADER_CACHE_MAX_SIZE=10G`) и DXVK (`~/.cache/dxvk`) без автоочистки. Параметры запуска в Steam: `nvgame %command%`.
* [ ] **2.5. Терминал, оболочка Fish и редакторы:** прямая надёжная установка Starship и шрифта JetBrainsMono Nerd Font (10 pt) из официальных релизов GitHub (с таймаутами подключения и автоповтором `--retry 2`, контекстом SELinux `restorecon` и автоочисткой временных файлов), настройка Fish (проверка `command -q starship` и защита от рекурсии `_starship_fish_prompt`; функция `upd` для DNF5 + Flatpak, функция `rtd3` для проверки статуса сна RTX 3050, алиасы `clean`, `gpuinfo`; индикатор времени выполнения команд слева перед промптом), смена оболочки пользователя на `/usr/bin/fish` через `usermod`, настройка Konsole (профиль `Fish` + цветовая схема `Newbl1nk`) и Nano (`~/.nanorc` и `/root/.nanorc`).
* [ ] **2.6. Сводка и перезагрузка:** вывод итогов этапа (`ffmpeg`, параметры Steam, Wayland/превью, оболочка) и запрос ручной перезагрузки перед переходом к Этапу 3.

### Этап 3: Управление ноутбуком Acer Nitro V15-51 (`setup.sh --step3`)

*Логика: проверка Secure Boot → сверка ядра и установка заголовков → получение архива DAMX → сборка модуля ядра и установка службы автопересборки → сводка, подсказка по клавише Nitro и запрос перезагрузки.*

* [ ] **3.1. Проверка Secure Boot, ядра, очистка старых записей DKMS и установка зависимостей:** вывод предупреждения при включённом Secure Boot, сверка загруженного ядра (`uname -r`) со старшим установленным пакетом `kernel-core`, установка сборочных зависимостей (`kernel-devel` под текущее ядро с fallback на актуальный пакет, `kernel-headers`, `gcc`, `make`, `tar`, `xz`) и очистка устаревших записей DKMS для `linuwu_sense`.
* [ ] **3.2. Получение релиза DAMX:** поиск локального архива `DAMX-*.tar.xz` по домашней директории (исключая `damx-archives`); при его отсутствии — загрузка свежего релиза через GitHub API, а при недоступности API или ошибке загрузки — резервный поиск в `damx-archives` и вывод инструкции при отсутствии файла.
* [ ] **3.3. Сборка `linuwu_sense` и установка DAMX:** пробная сборка модуля `linuwu_sense` (с автоматическим применением патча `strncpy -> strscpy` только при ошибке сборки и наличии `strscpy` в заголовках ядра), выгрузка старого модуля `modprobe -r linuwu_sense`, запуск оригинального установщика DAMX, обновление SELinux-контекстов `restorecon`, сохранение исходников в `/usr/src/linuwu-sense`, создание `/usr/local/libexec/linuwu-sense-rebuild.sh` (с проверкой через `modinfo`, `depmod -a` и точечным `restorecon -F "$(readlink -f "$MOD_PATH")"` для SELinux), включение службы `linuwu-sense-rebuild.service` (`Before=damx-daemon.service`), загрузка `modprobe linuwu_sense` и сохранение резервной копии архива в `damx-archives`.
* [ ] **3.4. Сводка, настройка клавиши Nitro и перезагрузка:** вывод статуса модуля и пути архива, напоминание о ручной привязке клавиши **Nitro** на команду `/usr/bin/DAMX` в настройках KDE Plasma и запрос перезагрузки перед финальной диагностикой.

### Этап 4: Финальная диагностика (`verify.sh`)

*Логика: запуск от обычного пользователя → проверка Secure Boot и ядра → детальный аудит 16 пунктов конфигурации с сохранением статуса → расширенная аппаратная сводка.*

* [ ] **4.1. Проверка среды запуска, Secure Boot и ядра:** скрипт запускается от обычного пользователя (можно вызывать через пункт 4 меню `setup.sh` — при отсутствии локального файла он автоматически загрузится с GitHub), выводит предупреждение при активном Secure Boot, запрашивает `sudo` для чтения системных конфигураций и сверяет текущее ядро (`uname -r`) со старшим установленным пакетом `kernel-core`.
* [ ] **4.2. Детальный аудит 16 пунктов конфигурации:** проверка DNF5 (`dnf5 --dump-main-config`) и RPM Fusion; Btrfs Assistant, Snapper (`ALLOW_USERS`), хука DNF5 (`libdnf5-plugin-actions`, `snapper.actions`, `dnf-snapper-{pre,post}`) и таймеров `snapper-cleanup.timer` + `fstrim.timer`; графического стека (NVIDIA + `power` + `cuda` + `libs.i686` + `intel-media-driver` + Vulkan `x86_64`/`i686` + `mesa-vulkan-drivers.i686`, службы сна `nvidia-{suspend,hibernate,resume}`, `rtd3_control == auto`, `Enabled (fine-grained)`, Dynamic Boost → `nvidia-powerd` active, `vulkaninfo --summary` для Intel + NVIDIA и `nvgame glxinfo -B` без `SIGPIPE` с повтором через `1.5с`); ZRAM; CAKE + BBR и `wifi.powersave = 2`; всех 6 параметров `sysctl`; `ntsync` (udev, `modules-load` и реальные права чтения/записи у пользователя без `root`); лимита `journald`; кодеков (`ffmpeg`, Bluetooth, 3 плагина GStreamer, `libva-nvidia-driver`) и живого VA-API (`vainfo`: `Intel iHD` + `VAEntrypointVLD`); PipeWire (`pw-metadata -n settings`: `clock.rate = 48000` в живой сессии); игрового стека (`steam`, `mangohud` + `mangohud.i686`, `nvgame` с `MESA_SHADER_CACHE_MAX_SIZE=10G`, `steam.desktop` с `PrefersNonDefaultGPU=false`, исключение Steam в `baloofilerc`, `git`, `kate`, `adb`, `gh`, `hunspell-ru`, `flathub`); блокировки `iTCO_wdt` (`modprobe.d`, `lsmod`, отсутствие во всех записях `grubby --info=ALL`) и сохранности `modprobe.blacklist=nouveau`; Konsole/Fish (`fish -n config.fish` и шелл пользователя `/usr/bin/fish`)/Starship (`starship` + `starship.toml`)/Nano (`~/.nanorc` + `/root/.nanorc`)/`wayland.conf` (`ELECTRON_OZONE_PLATFORM_HINT=auto`); DAMX (`damx-daemon.service` active + `/sys/devices/platform/acer-wmi/nitro_sense`) и `linuwu_sense`; упавших служб systemd; локалей `ru_RU` / `uk_UA` и `Europe/Kyiv`. Ожидаемый результат: `УСПЕШНО: 16 | ОШИБОК: 0` (код выхода `0`).
* [ ] **4.3. Сохранение статуса и расширенная аппаратная сводка:** запись результата и версии ядра в `~/.cache/fedora_verify_last.status` (`<успешно>/<всего>|<ядро>`) для индикатора в меню и вывод сводки: ядро, ФС (`btrfs`, свободное место и статус `fstrim.timer`), модель и температура накопителя `NVMe` (через `hwmon`), видеокарта с режимом `RTD3` и реальным состоянием сна (`[suspended]`/`[active]`, чтение строго до вызова `nvidia-smi`), объём и сжатие `ZRAM`, реальный статус энергосбережения `Wi-Fi` через `iw` (`off`), профиль питания ОС (`powerprofilesctl`), статус Secure Boot и модуля `linuwu_sense`.

## Часть II. Шпаргалка полезных команд

### 1. Игры, мониторинг GPU и Steam (NVIDIA + MangoHud)

* Запуск игры на дискретной NVIDIA с MangoHud (`no_display`) и кэшем шейдеров 10 ГБ (параметры запуска в Steam):

  ```text
  nvgame %command%
  ```

  *(Экран при старте чистый; **Правый Shift + F12** включает/скрывает оверлей с FPS и температурами. Для полного отключения MangoHud в конкретной игре: `NVGAME_NO_HUD=1 nvgame %command%`.)*

* Быстрая проверка сна дискретной видеокарты RTX 3050 без её пробуждения:

  ```fish
  rtd3
  ```

  *(Ожидаемый результат в простое: `NVIDIA (0000:01:00.0): suspended`.)*

* Проверка загрузки видеокарты NVIDIA и списка запущенных игр:

  ```fish
  gpuinfo
  ```

  *(Алиас для `nvidia-smi`.)*

### 2. Управление ноутбуком (Div Acer Manager Max — DAMX)

* Запуск графического интерфейса управления кулерами и батареей:

  ```fish
  DAMX
  ```

* Проверка статуса фоновой службы DAMX, сервиса автопересборки и модуля ядра `linuwu_sense`:

  ```fish
  systemctl status damx-daemon.service linuwu-sense-rebuild.service; lsmod | grep linuwu_sense
  ```

  *(Примечание: в `systemctl list-unit-files` для `damx-daemon.service` в столбце `PRESET` может отображаться `disabled`, но при штатной работе служба активна (`active (running)`). Служба `linuwu-sense-rebuild.service` имеет тип `oneshot` без `RemainAfterExit=yes`, поэтому после успешной отработки на старте системы её статус `inactive (dead)` является нормой.)*

### 3. Снимки системы Btrfs (Btrfs Assistant + Snapper)

* Запуск графического интерфейса управления снимками и подразделами Btrfs (через polkit-лаунчер, корректно работает в Wayland-сессии KDE):

  ```fish
  btrfs-assistant-launcher
  ```

  *(Также можно открывать Btrfs Assistant из меню приложений; прямой запуск `sudo btrfs-assistant` в Wayland может завершаться ошибкой подключения к дисплею.)*

* Просмотр списка созданных снимков в терминале:

  ```fish
  sudo snapper -c root list
  ```

* Создание ручного снимка перед экспериментами:

  ```fish
  sudo snapper -c root create -d "Перед настройкой"
  ```

* Проверка работы автоснимков DNF5 (выполнять после любого `dnf install` или `dnf upgrade`):

  ```fish
  sudo snapper -c root list | tail -4
  ```

  *(Ожидаемо: две новые строки с типом `pre` и `post` и описанием `dnf transaction`.)*

### 4. Обслуживание системы, ядро и алиасы Fish

* Полное обновление системы (DNF5 + Flatpak + репозитории + автоснимок Snapper):

  ```fish
  upd
  ```

  *(Функция в Fish: выполняет `sudo dnf upgrade -y --refresh` и при наличии `flatpak` обновляет также Flatpak-приложения через `flatpak update -y`.)*

* Очистка неиспользуемых пакетов и кэша DNF:

  ```fish
  clean
  ```

  *(Алиас для `sudo dnf autoremove -y && sudo dnf clean all`.)*

* Проверка упавших системных служб:

  ```fish
  systemctl --failed
  ```

* Проверка совпадения загруженного ядра со старшим установленным:

  ```fish
  uname -r && rpm -q kernel-core --last | head -n 1
  ```

### 5. Подключение Android-устройств (ADB)

* Проверка подключённого планшета/смартфона по USB (с включённой отладкой по USB):

  ```fish
  adb devices
  ```

* Перезагрузка устройства в режим загрузчика (Bootloader / Fastboot):

  ```fish
  adb reboot bootloader
  ```

### 6. Накопитель NVMe SSD и файловая система Btrfs

* Проверка параметров монтирования разделов (по умолчанию `relatime,compress=zstd:1`):

  ```fish
  findmnt -t btrfs -o TARGET,OPTIONS
  ```

* Ручной запуск очистки блоков SSD (TRIM):

  ```fish
  sudo fstrim -av
  ```

* Проверка занимаемого места системными логами `journald` (лимит 150 МБ):

  ```fish
  journalctl --disk-usage
  ```

### 7. Сеть и ядерные оптимизации

* Проверка сетевого планировщика CAKE и алгоритма BBR:

  ```fish
  sysctl net.core.default_qdisc net.ipv4.tcp_congestion_control
  ```

* Проверка работы драйвера синхронизации `ntsync` для Wine/Proton (ожидаются права `crw-rw-rw-`):

  ```fish
  ls -la /dev/ntsync
  ```

* Проверка сжатой оперативной памяти ZRAM:

  ```fish
  zramctl
  ```

### 8. Работа с репозиторием GitHub (`Slemen/Fedora`)

* Быстрый запуск меню установки на чистой системе:

  ```bash
  curl -fsSL "https://raw.githubusercontent.com/Slemen/Fedora/main/setup.sh?t=$(date +%s)" -o /tmp/setup.sh && bash /tmp/setup.sh
  ```

* Первичная настройка Git и авторизация GitHub после переустановки ОС (`gh` уже ставится на Этапе 2):

  ```fish
  git config --global user.name "Slemen"
  git config --global user.email "slemen@ukr.net"
  git config --global init.defaultBranch main
  gh auth login
  ```

* Отправка локальных изменений из папки `~/Документы/Fedora` на GitHub:

  ```fish
  cd ~/Документы/Fedora && git status -s && git add . && git commit -m "Update setup.sh, verify.sh and README.md" && git push
  ```

* Если правки уже вносились прямо на сайте GitHub (сначала подтянуть изменения):

  ```fish
  cd ~/Документы/Fedora && git pull --rebase && git push
  ```

* Фиксация прав `+x` (`100755`) при добавлении нового `.sh`-скрипта в репозиторий:

  ```fish
  chmod +x скрипт.sh && git update-index --chmod=+x скрипт.sh
  ```

## Часть III. Известные особенности и откат системы

### 1. Ограничения и особенности железа

* **Secure Boot в BIOS/UEFI:**
  Драйвер NVIDIA (`akmod-nvidia`) и драйвер управления вентиляторами Acer (`linuwu_sense`) компилируются локально под вашу систему и не имеют цифровой подписи Microsoft/Fedora. Если Secure Boot включён, ядро Linux перейдёт в режим Lockdown и откажется загружать оба модуля. Перед установкой скриптов обязательно выключите Secure Boot в настройках BIOS (на ноутбуках Acer для доступа к переключателю может потребоваться предварительно задать *Supervisor Password*).
* **Запуск GUI-приложений с правами root в Wayland:**
  В среде KDE Plasma на Wayland блокируются прямые вызовы графических программ через `sudo` (например, `sudo btrfs-assistant` завершится ошибкой подключения к X-серверу / Wayland-дисплею). Всегда запускайте Btrfs Assistant через ярлык в меню приложений или команду `btrfs-assistant-launcher`, которая использует безопасную авторизацию Polkit.
* **Привязка кнопки Nitro:**
  Аппаратная клавиша Nitro на клавиатуре ноутбука посылает стандартный скан-код. Для её работы откройте: *Параметры системы KDE → Клавиатура → Комбинации клавиш → Добавить команду* → укажите путь `/usr/bin/DAMX` и нажмите физическую клавишу Nitro для сохранения хоткея.

### 2. Откат изменений и восстановление системы

* **Полный откат системы на снимок Btrfs через графический интерфейс:**
  1. Запустите `btrfs-assistant-launcher`.
  2. Перейдите во вкладку **Snapper** и выберите нужный снимок из списка (например, созданный сразу после Этапа 1 чистый снимок).
  3. Нажмите кнопку **Restore** (Восстановить) и перезагрузите ноутбук. Корневой подтом системы мгновенно вернётся в состояние на момент создания снимка.
* **Откат снимка из текстовой консоли (TTY), если рабочий стол не загружается:**
  1. Перейдите в TTY, нажав `Ctrl + Alt + F3`, и войдите под своей учётной записью.
  2. Посмотрите список снимков: `sudo snapper -c root list`.
  3. Выполните откат на номер снимка: `sudo snapper --ambit classic rollback <НОМЕР_СНИМКА>`.
  4. Перезагрузитесь: `sudo reboot`.
* **Восстановление пользовательских файлов конфигураций:**
  Скрипты пост-установки перед перезаписью создают резервные копии с суффиксом `.pre-nitro.bak` (только если исходный файл существовал до запуска скрипта). Для ручного отката конкретного конфига скопируйте бэкап обратно:
  ```bash
  # Пример возврата оригинального конфига локали KDE:
  cp ~/.config/plasma-localerc.pre-nitro.bak ~/.config/plasma-localerc
  
  # Пример возврата оригинального профиля Konsole:
  cp ~/.local/share/konsole/Fish.profile.pre-nitro.bak ~/.local/share/konsole/Fish.profile
  
  # Удаление настройки Electron для Wayland (если вызвала артефакты в конкретном приложении):
  rm -f ~/.config/environment.d/wayland.conf
  ```
* **Отключение автоснимков DNF5:**
  Если вы решите отключить автоматическое создание снимков при каждой установке/обновлении пакетов, удалите файл правил DNF5:
  ```bash
  sudo rm -f /etc/dnf/libdnf5-plugins/actions.d/snapper.actions
  ```