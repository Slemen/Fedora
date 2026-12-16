# Установка, настройка и шпаргалка команд для Fedora KDE

**Оборудование:** Acer Nitro V15-51 (Intel Core i5-13420H + NVIDIA GeForce RTX 3050 6 ГБ)

> [!CAUTION]
> **Внимание:** скрипты созданы автором под собственные нужды и конкретное железо. Автор не несёт ответственности за последствия их использования.

## Содержание

* [Архитектура репозитория](#архитектура-репозитория)
* [Быстрый запуск и порядок установки](#быстрый-запуск-и-порядок-установки)
* [Часть I. Чек-лист установки и настройки (`setup.sh` и `verify.sh`)](#часть-i-чек-лист-установки-и-настройки-setupsh-и-verifysh)
  * [Этап 1: Базовая настройка, Snapper, NVIDIA + Power, Wi-Fi и udev (`setup.sh --step1`)](#этап-1-базовая-настройка-snapper-nvidia--power-wi-fi-и-udev-setupsh---step1)
  * [Этап 2: Кодеки, Steam, GameMode, MangoHud, nvgame и терминал (`setup.sh --step2`)](#этап-2-кодеки-steam-gamemode-mangohud-nvgame-и-терминал-setupsh---step2)
  * [Этап 3: Управление ноутбуком Acer Nitro V15-51 (`setup.sh --step3`)](#этап-3-управление-ноутбуком-acer-nitro-v15-51-setupsh---step3)
  * [Этап 4: Финальная диагностика (`verify.sh`)](#этап-4-финальная-диагностика-verifysh)
* [Часть II. Шпаргалка полезных команд](#часть-ii-шпаргалка-полезных-команд)
  * [1. Игры и Steam (NVIDIA + GameMode + MangoHud)](#1-игры-и-steam-nvidia--gamemode--mangohud)
  * [2. Управление ноутбуком (Div Acer Manager Max — DAMX)](#2-управление-ноутбуком-div-acer-manager-max--damx)
  * [3. Снимки системы Btrfs (Btrfs Assistant + Snapper)](#3-снимки-системы-btrfs-btrfs-assistant--snapper)
  * [4. Обслуживание системы, ядро и алиасы Fish](#4-обслуживание-системы-ядро-и-алиасы-fish)
  * [5. Подключение Android-устройств (ADB)](#5-подключение-android-устройств-adb)
  * [6. Накопитель NVMe SSD и файловая система Btrfs](#6-накопитель-nvme-ssd-и-файловая-система-btrfs)
  * [7. Сеть и ядерные оптимизации](#7-сеть-и-ядерные-оптимизации)
  * [8. Работа с репозиторием GitHub (`Slemen/Fedora`)](#8-работа-с-репозиторием-github-slemenfedora)

## Архитектура репозитория

Проект объединён в два самодостаточных исполняемых файла:

* **`setup.sh`** — единый интерактивный установщик и меню настройки (поддерживает как интерактивный выбор пунктов `1`–`6`, так и прямой вызов этапов через аргументы `--step1`, `--step2`, `--step3`, `--step1-2`).
* **`verify.sh`** — автономный скрипт диагностики из 16 проверок с сохранением результата в `~/.cache/fedora_verify_last.status` (возвращает код выхода `0`, если все 16 пунктов прошли успешно).

## Быстрый запуск и порядок установки

Заранее обновлять систему вручную перед запуском скриптов не обязательно: Этап 1 сам настроит DNF5, переключит зеркала на регион `eu`, подключит RPM Fusion и выполнит полное обновление с перезагрузкой. Скачивать архив `DAMX-*.tar.xz` из раздела *Releases* репозитория `PXDiv/Div-Acer-Manager-Max` заранее **не обязательно** — скрипт Этапа 3 скачает его автоматически через GitHub API (ручное сохранение в `~/Документы` или `~/Documents` требуется только при проблемах с сетью или исчерпании лимита запросов GitHub API).

### Правильный пошаговый порядок на чистой Fedora KDE

1. **Подготовка после установки ОС**
   * Отключите **Secure Boot** в BIOS/UEFI (иначе ядро не загрузит модули `nvidia` и `linuwu_sense`).
   * Подключите ноутбук к блоку питания и интернету.

2. **Этап 1 — база, обновление, Snapper и драйвер NVIDIA**
   * Откройте **Konsole** от имени обычного пользователя (не `root`) и выполните:

     ```bash
     curl -fsSL "https://raw.githubusercontent.com/Slemen/Fedora/main/setup.sh?t=$(date +%s)" -o /tmp/setup.sh && bash /tmp/setup.sh
     ```

   * Выберите пункт **1** (или пункт **5** *«База + Софт»*, который выполнит Этапы 1+2 подряд, но остановится на перезагрузку, если обновилось ядро). Скрипт настроит DNF5 и зеркала (`country=eu`), обновит систему, настроит Snapper, склонирует репозиторий в `~/Документы/Fedora`, соберёт модуль NVIDIA для нового ядра и предложит перезагрузку.

3. **Перезагрузка и эталонный снимок**
   * Перезагрузите ноутбук по таймеру (или через пункт **6** меню).
   * После входа в систему откройте **Btrfs Assistant → Snapper → New** и создайте первый чистый снимок.

4. **Этап 2 — кодеки, Steam, MangoHud, `nvgame`, Fish и Konsole**
   * Запустите локальное меню:

     ```bash
     bash ~/Документы/Fedora/setup.sh
     ```

     *(или `~/Documents/Fedora/setup.sh`)*

   * Выберите пункт **2** — после завершения скрипт запустит 15-секундный таймер перезагрузки (отменяется вводом `N`).

5. **Этап 3 — Div Acer Manager Max (`DAMX` — кулеры и батарея)**
   * Снова запустите `bash ~/Документы/Fedora/setup.sh`, выберите пункт **3** — после завершения скрипт запустит 15-секундный таймер перезагрузки (отменяется вводом `N`).
   * После входа при необходимости назначьте клавишу **Nitro** на команду `DAMX` в настройках KDE.

6. **Этап 4 — финальная диагностика**
   * После последней перезагрузки запустите `bash ~/Документы/Fedora/setup.sh` и выберите пункт **4** (или выполните `bash ~/Документы/Fedora/verify.sh` напрямую), чтобы убедиться, что все 16 проверок имеют статус `[ OK ]` (`УСПЕШНО: 16 | ОШИБОК: 0`).

## Часть I. Чек-лист установки и настройки (`setup.sh` и `verify.sh`)

### Этап 1: Базовая настройка, Snapper, NVIDIA + Power, Wi-Fi и udev (`setup.sh --step1`)

*Логика: проверка сети и места на диске → настройка DNF5 и зеркал → подключение RPM Fusion → локаль, обновление, клонирование репозитория и Snapper → сборка драйверов NVIDIA и служб питания → ядерные оптимизации и udev → перезагрузка.*

* [ ] **1.1. Проверка сети, диска и настройка DNF5:** проверка доступности `fedoraproject.org`, проверка свободного места на `/` (не менее 3 ГБ; для режима `--step1-2` — не менее 5 ГБ), настройка DNF5 (`defaultyes=True`, `ip_resolve=4`, `max_parallel_downloads=5`), ограничение зеркал `fedora` и `updates` регионом `eu` и сброс кэша DNF.
* [ ] **1.2. Подключение репозиториев:** активация RPM Fusion (Free и Nonfree), метаданных AppStream (`rpmfusion-free-appstream-data`, `rpmfusion-nonfree-appstream-data` для KDE Discover) и `fedora-cisco-openh264`.
* [ ] **1.3. Локаль и часовой пояс:** установка `glibc-langpack-uk` и `glibc-langpack-ru`, настройка `LANG=ru_RU.UTF-8` и `uk_UA.UTF-8` для числовых и денежных форматов (с очисткой `LC_TIME=` из `/etc/locale.conf` и записью `~/.config/plasma-localerc` без `LC_TIME` с сохранением резервной копии `.pre-nitro.bak`), установка часового пояса `Europe/Kyiv`.
* [ ] **1.4. Обновление системы, репозиторий и Btrfs Assistant + Snapper:** полное обновление пакетов, установка `btrfs-assistant`, `snapper`, `libdnf5-plugin-actions` и `git`; автоклонирование репозитория в `~/Документы/Fedora` (или `~/Documents/Fedora`); создание конфигурации `root` (`SYNC_ACL=yes`, `TIMELINE_CREATE=no`, `NUMBER_CLEANUP=yes`, `NUMBER_LIMIT=10`, `NUMBER_LIMIT_IMPORTANT=5`, `EMPTY_PRE_POST_CLEANUP=yes`, `restorecon -F /.snapshots`), безопасное добавление пользователя в `ALLOW_USERS`, включение `snapper-cleanup.timer` (и отключение лишнего `snapper-timeline.timer`), а также настройка автоснимков при транзакциях DNF5 через `/usr/local/bin/dnf-snapper-{pre,post}` и `/etc/dnf/libdnf5-plugins/actions.d/snapper.actions`.
* [ ] **1.5. Графический стек NVIDIA, управление питанием и Intel:** установка `kernel-devel`, `akmod-nvidia` (с защитой `dnf mark user akmod-nvidia` от `autoremove`), пакета управления сном `xorg-x11-drv-nvidia-power` (с включением служб `nvidia-suspend`, `nvidia-hibernate` и `nvidia-resume`), CUDA, 32-битных библиотек `xorg-x11-drv-nvidia-libs.i686`, `vulkan-loader` (`x86_64` и `i686`), `mesa-vulkan-drivers.i686`, `vulkan-tools`, `mesa-demos`, `intel-media-driver` (и опционально `intel-vpl-gpu-rt`); контроль сборки модуля через `akmods` с индикатором прогресса и логом `nitro-build-<kver>.log`.
* [ ] **1.6. Ядерные и сетевые оптимизации (`sysctl`, модули, Wi-Fi):**
  * Запись параметров в `/etc/sysctl.d/99-nitro-tweaks.conf`: сетевой планировщик CAKE + BBR (`net.core.default_qdisc = cake`, `net.ipv4.tcp_congestion_control = bbr`), оптимизация памяти, ZRAM и CPU (`vm.swappiness = 180`, `vm.max_map_count = 2147483642`, `vm.vfs_cache_pressure = 50`, `vm.compaction_proactiveness = 0`, `kernel.nmi_watchdog = 0`, `kernel.split_lock_mitigate = 0`).
  * Автозагрузка модулей `tcp_bbr`, `sch_cake` и `ntsync` через `/etc/modules-load.d/`.
  * Отключение энергосбережения Wi-Fi в `/etc/NetworkManager/conf.d/wifi-powersave-off.conf`.
* [ ] **1.7. Правила udev (`/etc/udev/rules.d/99-gaming-optimizations.rules`):** предоставление пользовательского доступа к устройству синхронизации `/dev/ntsync` для Wine/Proton.
* [ ] **1.8. Системное обслуживание и журналы:** ограничение размера логов `systemd-journald` до 150 МБ (`RuntimeMaxUse=50M`) и надёжная блокировка аппаратного таймера `iTCO_wdt` (через `modprobe.d`, выгрузку модуля и `grubby`).
* [ ] **1.9. Перезагрузка и первый снимок:** автоматическая перезагрузка через 15 секунд (или вручную через пункт 6 меню) и создание первого эталонного снимка в **Btrfs Assistant (вкладка Snapper → New)**.

### Этап 2: Кодеки, Steam, GameMode, MangoHud, nvgame и терминал (`setup.sh --step2`)

*Логика: проверка сети и RPM Fusion → мультимедиа и VA-API → игровой и базовый софт → настройка подсистем (Flathub, PipeWire, Baloo, MangoHud) → игровой враппер → настройка оболочки и терминала → перезагрузка.*

* [ ] **2.1. Мультимедиа-стек:** замена `ffmpeg-free` на полный `ffmpeg` (с `--setopt=allow_vendor_change=1`; если `ffmpeg` уже установлен — шаг пропускается), установка кодеков GStreamer, Bluetooth-кодеков (`libfreeaptx`, `libldac`, `fdk-aac`) и драйвера аппаратного декодирования `libva-nvidia-driver` (с fallback на `nvidia-vaapi-driver`).
* [ ] **2.2. Игровой софт, утилиты и локальный репозиторий:** установка `steam` (с созданием пользовательского ярлыка `~/.local/share/applications/steam.desktop` с `PrefersNonDefaultGPU=false` и обновлением кэша `kbuildsycoca6`), `gamemode` и `mangohud` (включая 32-битные `gamemode.i686` и `mangohud.i686`, с добавлением пользователя в группу `gamemode`), базовых утилит (`fish`, `kate`, `android-tools`, `unzip`, `nano-default-editor`/`nano`), словаря `hunspell-ru` и проверка наличия локального репозитория.
* [ ] **2.3. Подсистемы рабочего стола, звука и MangoHud:** подключение системного репозитория Flathub, настройка частоты дискретизации PipeWire (`default.clock.rate = 48000`), исключение каталога `~/.local/share/Steam` из индексатора KDE Baloo (внутри секции `[General]` с сохранением уже исключённых папок и перезапуском `kde-baloo.service`) и создание конфигурации `~/.config/MangoHud/MangoHud.conf` (оверлей скрыт при старте через `no_display`, вызывается клавишами **Правый Shift + F12**, отображает FPS, время кадра, температуры GPU/CPU, VRAM/RAM, драйвер Vulkan, Wine/Proton и статус `gamemode`).
* [ ] **2.4. Игровой враппер `/usr/local/bin/nvgame`:** создание скрипта (с проверкой аргументов, защитой от запуска от `root` и запуском через `mangohud gamemoderun`, с возможностью отключить HUD через `NVGAME_NO_HUD=1`) для запуска игр на дискретной NVIDIA (`__VK_LAYER_NV_optimus=NVIDIA_only`, `DXVK_ENABLE_NVAPI=1`, `PROTON_ENABLE_NVAPI=1`) с кэшем шейдеров до 10 ГБ в `~/.cache/nvidia/GLCache` и DXVK state cache в `~/.cache/dxvk` без автоочистки. Параметры запуска в Steam: `nvgame %command%`.
* [ ] **2.5. Терминал, оболочка Fish и редакторы:** прямая установка Starship и шрифта JetBrainsMono Nerd Font (10 pt) из официальных релизов GitHub (с проверкой целостности архивов и автоочисткой временных файлов), настройка Fish (алиасы `upd`, `clean`, `gpuinfo`; индикатор времени выполнения команд слева перед промптом), смена оболочки пользователя на `/usr/bin/fish` через `usermod`, настройка Konsole (профиль `Fish` + цветовая схема `Newbl1nk`) и Nano (`~/.nanorc` и `/root/.nanorc`).
* [ ] **2.6. Перезагрузка:** 15-секундный таймер по завершении этапа (или пункт 6 меню) перед переходом к Этапу 3.

### Этап 3: Управление ноутбуком Acer Nitro V15-51 (`setup.sh --step3`)

*Логика: сверка ядра и установка заголовков → получение архива DAMX → сборка модуля ядра и установка службы автопересборки → ручная привязка кнопки и перезагрузка.*

* [ ] **3.1. Проверка ядра, очистка старых записей DKMS и установка зависимостей:** сверка загруженного ядра (`uname -r`) со старшим установленным пакетом `kernel-core`, установка сборочных зависимостей (`kernel-devel` под текущее ядро с fallback на актуальный пакет, `kernel-headers`, `gcc`, `make`, `tar`, `xz`) и очистка устаревших записей DKMS для `linuwu_sense`.
* [ ] **3.2. Получение релиза DAMX:** поиск локального архива `DAMX-*.tar.xz` в домашней директории (исключая `damx-archives`); при его отсутствии — загрузка свежего релиза через GitHub API, а при недоступности API или ошибке загрузки — резервный поиск в `damx-archives`.
* [ ] **3.3. Сборка `linuwu_sense` и установка DAMX:** пробная сборка модуля `linuwu_sense` (с автоматическим применением патча `strncpy -> strscpy` только в случае, если пробная сборка не удалась и ядро использует `strscpy`), установка DAMX, сохранение исходников в `/usr/src/linuwu-sense`, создание скрипта `/usr/local/libexec/linuwu-sense-rebuild.sh` (с проверкой через `modinfo`), включение службы `linuwu-sense-rebuild.service` (`Before=damx-daemon.service`) для автопересборки при обновлении ядра, мгновенная загрузка модуля `modprobe linuwu_sense` и сохранение резервной копии архива в `damx-archives`.
* [ ] **3.4. Настройка горячей клавиши и перезагрузка:** ручная привязка кнопки **Nitro** на команду `DAMX` в настройках KDE Plasma и перезагрузка по 15-секундному таймеру (или через пункт 6 меню) перед финальной диагностикой.

### Этап 4: Финальная диагностика (`verify.sh`)

*Логика: запуск от обычного пользователя → проверка актуальности ядра → аудит 16 пунктов конфигурации с сохранением статуса → вывод аппаратной сводки.*

* [ ] **4.1. Проверка среды запуска и ядра:** скрипт запускается от обычного пользователя (можно вызывать через пункт 4 меню `setup.sh` — при отсутствии локального файла он автоматически загрузится с GitHub), запрашивает `sudo` для чтения системных конфигураций и сверяет текущее ядро (`uname -r`) со старшим установленным пакетом `kernel-core`.
* [ ] **4.2. Аудит 16 пунктов конфигурации:** проверка DNF5 (`dnf5 --dump-main-config`) и RPM Fusion, `ALLOW_USERS` и хука DNF5 (`libdnf5-plugin-actions`, `snapper.actions`, `dnf-snapper-{pre,post}`), графического стека (NVIDIA + `xorg-x11-drv-nvidia-power` + `xorg-x11-drv-nvidia-libs.i686` + `intel-media-driver` + Vulkan), ZRAM, CAKE + BBR и Wi-Fi, всех 6 параметров `sysctl`, `ntsync`, лимита `journald`, кодеков и VA-API, PipeWire, игровых утилит (Steam, GameMode, MangoHud, `MangoHud.conf`, `nvgame`, Git, Kate, ADB), блокировки `iTCO_wdt`, Konsole/Fish/Starship/Nano, DAMX и `linuwu_sense`, упавших служб systemd и локалей `ru_RU` / `uk_UA`. Ожидаемый результат: `УСПЕШНО: 16 | ОШИБОК: 0` (код выхода `0`).
* [ ] **4.3. Сохранение статуса и аппаратная сводка:** запись результата и версии ядра в `~/.cache/fedora_verify_last.status` (`<успешно>/<всего>|<ядро>`) для индикатора в меню и вывод сводки оборудования (чтение статуса RTD3 строго до вызова `nvidia-smi`, данные видеокарты, ZRAM и модуля `linuwu_sense`).

## Часть II. Шпаргалка полезных команд

### 1. Игры и Steam (NVIDIA + GameMode + MangoHud)

* Запуск игры на дискретной NVIDIA с GameMode, MangoHud (`no_display`) и кэшем шейдеров 10 ГБ (параметры запуска в Steam):

  ```text
  nvgame %command%
  ```

  *(Экран при старте чистый; **Правый Shift + F12** включает/скрывает оверлей с FPS, температурами и `GAMEMODE ON`. Для полного отключения MangoHud в конкретной игре: `NVGAME_NO_HUD=1 nvgame %command%`.)*

* Проверка активности GameMode (выполнять при запущенной игре):

  ```fish
  gamemoded -s
  ```

  *(Ожидаемый ответ: `gamemode is active`.)*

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

* Полное обновление системы (DNF + репозитории + автоснимок Snapper):

  ```fish
  upd
  ```

  *(Алиас для `sudo dnf upgrade -y --refresh`.)*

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

* Проверка работы драйвера синхронизации `ntsync` для Wine/Proton:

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

* Отправка обновлений из локальной папки `~/Документы/Fedora` на GitHub:

  ```fish
  cd ~/Документы/Fedora && git status && git add . && git commit -m "Refactor to setup.sh and verify.sh" && git push origin main
  ```