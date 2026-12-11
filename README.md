# Установка, настройка и шпаргалка команд для Fedora KDE (версия v61)

**Оборудование:** Acer Nitro V15-51 (Intel Core i5-13420H + NVIDIA GeForce RTX 3050 6GB)  
*Внимание: скрипты созданы автором под собственные нужды и конкретное железо. Автор не несёт ответственности за последствия его использования.*

---

## Содержание

* [Быстрый запуск и порядок установки](#быстрый-запуск-и-порядок-установки)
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

## Быстрый запуск и порядок установки

### Подготовка перед стартом
1. Отключите **Secure Boot** в BIOS/UEFI (чтобы загрузились модули ядра `nvidia` и `linuwu_sense`).
2. Подключите ноутбук к блоку питания и интернету.
3. Скачивать архив `DAMX-*.tar.xz` из раздела *Releases* репозитория `PXDiv/Div-Acer-Manager-Max` заранее **не обязательно** — скрипт Этапа 3 скачает его сам с GitHub (ручное сохранение в **`~/Документы`** или `~/Documents` нужно только при проблемах с сетью или лимите запросов GitHub API).

### Пошаговая установка
1. **Этап 1 (База, NVIDIA, Btrfs, сеть и клонирование репозитория):**
   Откройте Konsole и запустите:
   ```bash
   curl -fsSL https://raw.githubusercontent.com/Slemen/Fedora/refs/heads/main/install.sh -o /tmp/install.sh && bash /tmp/install.sh