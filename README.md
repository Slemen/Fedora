# Установка, настройка и шпаргалка команд для Fedora KDE (версия v60)

**Оборудование:** Acer Nitro V15-51 (Intel Core i5-13420H + NVIDIA GeForce RTX 3050 6GB)  
*Внимание: скрипты созданы автором под собственные нужды и конкретное железо. Автор не несёт ответственности за последствия его использования.*

---

## Содержание

* [Быстрый запуск на чистой системе](#быстрый-запуск-на-чистой-системе)
* [Часть I. Чек-лист установки и настройки](#часть-i-чек-лист-установки-и-настройки)
  * [Этап 1: Базовая настройка, Btrfs Assistant, NVIDIA, Wi-Fi и udev (`01_base_and_nvidia.sh`)](#этап-1-базовая-настройка-btrfs-assistant-nvidia-wi-fi-и-udev-01_base_and_nvidiash)
  * [Этап 2: Кодеки, Steam, GameMode, nvgame, утилиты и терминал (`02_software_and_env.sh`)](#этап-2-кодеки-steam-gamemode-nvgame-утилиты-и-терминал-02_software_and_envsh)
  * [Этап 3: Управление ноутбуком Acer Nitro V15-51 (`03_install_damx.sh`)](#этап-3-управление-ноутбуком-acer-nitro-v15-51-03_install_damxsh)
  * [Этап 4: Финальная диагностика (`04_verify_setup.sh`)](#этап-4-финальная-диагностика-04_verify_setupsh)
* [Часть II. Шпаргалка полезных команд](#часть-ii-шпаргалка-полезных-команд)
  * [1. Игры и Steam (NVIDIA + GameMode)](#1-игры-и-steam-nvidia--gamemode)
  * [2. Управление ноутбуком (Div Acer Manager Max — DAMX)](#2-управление-ноутбуком-div-acer-manager-max--damx)
  * [3. Снимки системы Btrfs (Btrfs Assistant + Snapper)](#3-снимки-системы-btrfs-btrfs-assistant--snapper)
  * [4. Обслуживание системы и алиасы Fish](#4-обслуживание-системы-и-алиасы-fish)
  * [5. Подключение Android-устройств (ADB)](#5-подключение-android-устройств-adb)
  * [6. Накопитель NVMe SSD и файловая система Btrfs](#6-накопитель-nvme-ssd-и-файловая-система-btrfs)
  * [7. Сеть и ядерные оптимизации](#7-сеть-и-ядерные-оптимизации)
  * [8. Работа с репозиторием GitHub (`Slemen/Fedora`)](#8-работа-с-репозиторием-github-slemenfedora)

---

## Быстрый запуск на чистой системе

```bash
curl -fsSL https://raw.githubusercontent.com/Slemen/Fedora/refs/heads/main/install.sh -o /tmp/install.sh && bash /tmp/install.sh
```

---

## Часть I. Чек-лист установки и настройки

### Этап 1: Базовая настройка, Btrfs Assistant, NVIDIA, Wi-Fi и udev (`01_base_and_nvidia.sh`)

- [ ] **1.1.** Проверка сети (`fedoraproject.org`) и настройка пакетного менеджера DNF5 (`/etc/dnf/dnf.conf`): `[main]`, `defaultyes=True`, `ip_resolve=4`, `max_parallel_downloads=5`.
- [ ] **1.2.** Подключение репозиториев RPM Fusion (Free и Nonfree) и `fedora-cisco-openh264`.
- [ ] **1.3.** Настройка локали (`ru_RU.UTF-8` для интерфейса и даты/времени с наследованием `LC_TIME`, `uk_UA.UTF-8` для валюты, чисел, адресов и остальных форматов в `/etc/locale.conf` и `~/.config/plasma-localerc`), часового пояса `Europe/Kyiv`, полное обновление системы, установка **Btrfs Assistant + Snapper** (`libdnf5-plugin-actions`), создание конфигурации `root`, безопасное обновление `ALLOW_USERS` (с сохранением существующих пользователей без `root`), включение `snapper-cleanup.timer` и настройка автоснимков при `dnf upgrade`.
- [ ] **1.4.** Установка графического стека (`akmod-nvidia`, CUDA, `vulkan-loader`, `intel-media-driver`) и контроль сборки модуля через `akmods` с индикатором прогресса по целевому ядру и проверкой логов ошибок.
- [ ] **1.5.** Ядерные и сетевые твики `sysctl` (`/etc/sysctl.d/99-nitro-tweaks.conf`) и Wi-Fi:
  - Сетевой планировщик `CAKE` + `BBR` (`net.core.default_qdisc = cake`, `net.ipv4.tcp_congestion_control = bbr`)
  - Автозагрузка модулей `tcp_bbr`, `sch_cake` и `ntsync` (`/etc/modules-load.d/`)
  - Отключение энергосбережения Wi-Fi (`/etc/NetworkManager/conf.d/wifi-powersave-off.conf`)
  - Оптимизация памяти, ZRAM и CPU: `vm.swappiness = 180`, `vm.max_map_count = 2147483642`, `vm.vfs_cache_pressure = 50`, `vm.compaction_proactiveness = 0`, `kernel.nmi_watchdog = 0`, `kernel.split_lock_mitigate = 0`
- [ ] **1.6.** Правила `udev` (`/etc/udev/rules.d/99-gaming-optimizations.rules`):
  - Доступ к устройству синхронизации `/dev/ntsync` для Wine/Proton
- [ ] **1.7.** Ограничение размера логов `systemd-journald` до 150 МБ.
- [ ] **1.8.** Надёжная блокировка аппаратного таймера `iTCO_wdt` (`modprobe.d`, немедленная выгрузка модуля и `grubby`).
- [ ] **1.9.** **Перезагрузка** (автоматически через 15 сек по завершении этапа или вручную через пункт 5 меню) и создание первого эталонного снимка в **Btrfs Assistant** (вкладка Snapper → New).

---

### Этап 2: Кодеки, Steam, GameMode, nvgame, утилиты и терминал (`02_software_and_env.sh`)

- [ ] **2.1.** Проверка сети (`fedoraproject.org`), замена `ffmpeg-free` на полный `ffmpeg`, установка кодеков GStreamer, Bluetooth-кодеков (`libfreeaptx`, `libldac`, `fdk-aac`) и драйвера `libva-nvidia-driver`.
- [ ] **2.2.** Установка чистого Steam (`steam` и `steam-devices`), GameMode (с добавлением пользователя в группу `gamemode`), базовых утилит (`fish`, `git`, `kate`, `android-tools`, `unzip`) и словаря `hunspell-ru`.
- [ ] **2.3.** Подключение системного репозитория Flathub, настройка частоты дискретизации PipeWire (`default.clock.rate = 48000` на динамическом буфере без принудительного `min-quantum`) и исключение каталога `~/.local/share/Steam` из индексатора файлов KDE Baloo (с сохранением уже существующих исключённых папок).
- [ ] **2.4.** Создание враппера `/usr/local/bin/nvgame`:
  - Дискретная карта NVIDIA + `gamemoderun`
  - Кэш шейдеров NVIDIA (10 ГБ) и `DXVK_STATE_CACHE=1` без автоочистки
  - *Параметры запуска игры в Steam:* `nvgame %command%`
- [ ] **2.5.** Прямая установка Starship и шрифта JetBrainsMono Nerd Font (`10pt`) из официальных релизов GitHub (с проверкой целостности архивов и автоочисткой временных файлов), настройка Fish (алиасы `upd`, `clean`, `gpuinfo`; индикатор времени выполнения команд в минутах и секундах слева перед промптом), смена оболочки пользователя на `/usr/bin/fish` через `usermod`, настройка Konsole (профиль `Fish` + схема `Newbl1nk`) и Nano.
- [ ] **2.6.** **Перезагрузка** (15-секундный таймер по завершении этапа или пункт 5 меню) перед Этапом 3.

---

### Этап 3: Управление ноутбуком Acer Nitro V15-51 (`03_install_damx.sh`)

- [ ] **3.1.** Проверка совпадения загруженного ядра с последним установленным, очистка устаревших записей DKMS, установка `kernel-devel` и `kernel-devel-$(uname -r)` и компиляция `linuwu_sense` (с патчем `strncpy` -> `strscpy` для совместимости со свежими ядрами).
- [ ] **3.2.** Поиск локального архива `DAMX-*.tar.xz` в `~/Документы` или `~/Documents` (с резервным поиском в `damx-archives`), установка, сохранение пропатченных исходников в `/usr/src/linuwu-sense`, создание каталога `/usr/local/libexec`, включение сервиса `linuwu-sense-rebuild.service` для автоматической пересборки `linuwu_sense` при загрузке нового ядра и перенос архива в каталог `damx-archives`.
- [ ] **3.3.** Ручная привязка кнопки Nitro на команду `DAMX` в настройках KDE Plasma.
- [ ] **3.4.** **Перезагрузка** (15-секундный таймер по завершении этапа или пункт 5 меню) перед Этапом 4 (финальной диагностикой).

---

### Этап 4: Финальная диагностика (`04_verify_setup.sh`)

- [ ] **4.1.** Проверка всех 16 актуальных пунктов конфигурации с учётом RTD3 для RTX 3050, `vm.max_map_count` и автопересборки `linuwu_sense` (ожидаемый результат: `УСПЕШНО: 16 | ОШИБОК: 0`).

---

## Часть II. Шпаргалка полезных команд

### 1. Игры и Steam (NVIDIA + GameMode)

* **Запуск игры на дискретной NVIDIA с GameMode и кэшем шейдеров 10 ГБ (Параметры запуска в Steam):**
  ```text
  nvgame %command%
  ```
* **Проверка активности GameMode (выполнять при запущенной игре):**
  ```fish
  gamemoded -s
  ```
  *(Ожидаемый ответ: `gamemode is active`)*
* **Проверка загрузки видеокарты NVIDIA и списка запущенных игр:**
  ```fish
  gpuinfo
  ```
  *(Алиас для `nvidia-smi`)*

---

### 2. Управление ноутбуком (Div Acer Manager Max — DAMX)

* **Запуск графического интерфейса управления кулерами и батареей:**
  ```fish
  DAMX
  ```
* **Проверка статуса фоновой службы DAMX, сервиса автопересборки и модуля ядра `linuwu_sense`:**
  ```fish
  systemctl status damx-daemon.service linuwu-sense-rebuild.service
  lsmod | grep linuwu_sense
  ```
  *(Примечание: в выводе `systemctl list-unit-files` для `damx-daemon.service` в столбце `PRESET` может отображаться `disabled`, при этом сама служба при штатной работе активна и запущена.)*

---

### 3. Снимки системы Btrfs (Btrfs Assistant + Snapper)

* **Запуск графического интерфейса управления снимками и подразделами Btrfs:**
  ```fish
  sudo btrfs-assistant
  ```
* **Просмотр списка созданных снимков в терминале:**
  ```fish
  sudo snapper -c root list
  ```
* **Создание ручного снимка перед экспериментами:**
  ```fish
  sudo snapper -c root create -d "Перед настройкой"
  ```

---

### 4. Обслуживание системы и алиасы Fish

* **Полное обновление системы (DNF + репозитории + автоснимок Snapper):**
  ```fish
  upd
  ```
  *(Алиас для `sudo dnf upgrade -y --refresh`)*
* **Очистка неиспользуемых пакетов и кэша DNF:**
  ```fish
  clean
  ```
  *(Алиас для `sudo dnf autoremove -y && sudo dnf clean all`)*
* **Проверка упавших системных служб:**
  ```fish
  systemctl --failed
  ```

---

### 5. Подключение Android-устройств (ADB)

* **Проверка подключённого планшета/смартфона по USB (с включённой отладкой по USB):**
  ```fish
  adb devices
  ```
* **Перезагрузка устройства в режим загрузчика (Bootloader / Fastboot):**
  ```fish
  adb reboot bootloader
  ```

---

### 6. Накопитель NVMe SSD и файловая система Btrfs

* **Проверка параметров монтирования разделов (по умолчанию `relatime,compress=zstd:1`):**
  ```fish
  findmnt -t btrfs -o TARGET,OPTIONS
  ```
* **Ручной запуск очистки блоков SSD (TRIM):**
  ```fish
  sudo fstrim -av
  ```
* **Проверка занимаемого места системными логами `journald` (лимит 150 МБ):**
  ```fish
  journalctl --disk-usage
  ```

---

### 7. Сеть и ядерные оптимизации

* **Проверка сетевого планировщика CAKE и алгоритма BBR:**
  ```fish
  sysctl net.core.default_qdisc net.ipv4.tcp_congestion_control
  ```
* **Проверка работы драйвера синхронизации `ntsync` для Wine/Proton:**
  ```fish
  ls -la /dev/ntsync
  ```
* **Проверка сжатой оперативной памяти ZRAM:**
  ```fish
  zramctl
  ```

---

### 8. Работа с репозиторием GitHub (`Slemen/Fedora`)

* **Быстрый запуск меню установки на чистой системе:**
  ```bash
  curl -fsSL https://raw.githubusercontent.com/Slemen/Fedora/refs/heads/main/install.sh -o /tmp/install.sh && bash /tmp/install.sh
  ```
* **Отправка обновлений из локальной папки `~/Fedora` на GitHub:**
  ```fish
  cd ~/Fedora
  git status
  git add .
  git commit -m "Update scripts to v60"
  git push origin main
  ```
