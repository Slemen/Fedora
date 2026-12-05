# Шпаргалка полезных команд для Fedora KDE (Acer Nitro V15-51)

## 1. Игры и Steam (NVIDIA + GameMode)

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

## 2. Управление ноутбуком (Div Acer Manager Max — DAMX)

* **Запуск графического интерфейса управления кулерами и батареей:**
  ```fish
  DAMX
  ```
* **Проверка статуса фоновой службы DAMX и модуля ядра `linuwu_sense`:**
  ```fish
  systemctl status damx-daemon.service
  lsmod | grep linuwu_sense
  ```
  *(Примечание: в выводе `systemctl list-unit-files` для `damx-daemon.service` в столбце `PRESET` может отображаться `disabled`, при этом сама служба при штатной работе активна и запущена.)*

---

## 3. Снимки системы Btrfs (Btrfs Assistant + Snapper)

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

## 4. Обслуживание системы и алиасы Fish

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

## 5. Подключение Android-устройств (ADB)

* **Проверка подключённого планшета/смартфона по USB (с включённой отладкой по USB):**
  ```fish
  adb devices
  ```
* **Перезагрузка устройства в режим загрузчика (Bootloader / Fastboot):**
  ```fish
  adb reboot bootloader
  ```

---

## 6. Накопитель NVMe SSD и файловая система Btrfs

* **Проверка параметров монтирования разделов (по умолчанию `relatime,compress=zstd:1`):**
  ```fish
  findmnt -t btrfs -o TARGET,OPTIONS
  ```
* **Проверка планировщика ввода-вывода NVMe (должно быть `[none]`; при нескольких SSD проверьте также `nvme1n1` и т.д.):**
  ```fish
  cat /sys/block/nvme0n1/queue/scheduler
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

## 7. Сеть и ядерные оптимизации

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

## 8. Работа с репозиторием GitHub (`Slemen/Fedora`)

* **Быстрый запуск меню установки на чистой системе:**
  ```bash
  curl -fsSL https://raw.githubusercontent.com/Slemen/Fedora/main/install.sh -o /tmp/install.sh && bash /tmp/install.sh
  ```
* **Отправка обновлений из локальной папки `~/Fedora` на GitHub:**
  ```fish
  cd ~/Fedora
  git status
  git add .
  git commit -m "Update scripts to v60"
  git push origin main
  ```
