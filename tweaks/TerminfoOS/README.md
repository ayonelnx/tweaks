# Terminfo OS

Твик для SpringBoard: виджет на экране блокировки **в духе fastfetch/neofetch** —
ASCII-лого Apple слева и системная информация справа. Вместо часов.

Пример вывода:

```
                    'c.      mobile@Ayone's iPhone
                 ,xNMM.      ─────────────────────
               .OMMMMo       OS:        iOS 15.8.3 (21H357)
               lMM"          Host:      iPhone 7 (iPhone9,1)
     .;loddo:.  .olloddol;.  Kernel:    21.7.0
   cKMMMMMMMMMMNWMMMMM...    Uptime:    3d 4h 12m
 ...                         Date:      26 Dec 2026
                             Resolution: 750x1334
                             DE:        SpringBoard
                             CPU:       4 cores
                             Memory:    1842MiB / 2048MiB
                             Storage:   18.4GiB / 32.0GiB
                             Battery:   87%
                             Jailbreak: rootless
                             Packages:  143 (dpkg)
```

## Что делает

- Хук на `SBFLockScreenDateView`: полностью убирает системные часы/дату
  (контейнеры отсоединяются, все системные label'ы скрываются — ничего не «двойнится»).
- Рисует свой monospace-блок (`SF Mono` через `monospacedSystemFontOfSize:`):
  - **лого** — ASCII-art Apple в стиле neofetch;
  - **заголовок** `user@имя-устройства` + разделитель;
  - 13 полей: OS, Host (модель + `iPhone9,1`), Kernel, Uptime, Date,
    Resolution, DE, CPU (ядра), Memory, Storage, Battery, Jailbreak, Packages (dpkg).
- Шрифт автоматически подбирается под ширину экрана (12 pt вплоть до ~6.5 pt),
  блок центрируется по горизонтали и начинается сверху от области даты.
- Тень текста — читается на любой обоине.
- Обновление данных: при layout + раз в 30 секунд (пока экран блокировки виден).

## Поддержка

| Схема | Архитектура | iOS | Джейлбрейки |
|---|---|---|---|
| rootless (по умолчанию) | `iphoneos-arm64` | 15.0+ | Dopamine, palera1n rootless |
| rootful | `iphoneos-arm` | 14.0+ | palera1n rootful (iOS 15), checkra1n, unc0ver |

## Сборка (Theos)

```sh
# rootless (iOS 15+) — режим по умолчанию
make package FINALPACKAGE=1

# rootful (iOS 14+, включая iOS 15 rootful)
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=
```

После установки SpringBoard перезапустится сам (`INSTALL_TARGET_PROCESSES`).

В этом репозитории твик собирается автоматически через CI и публикуется в
`https://ayone.is-a.dev/repo-sileo/` — см. корень репозитория.

## Примечания

- Модели устройств распознаются по `utsname.machine` (таблица iPhone 7…16);
  неизвестные модели показываются просто как `iPhoneXY,Z`.
- Количество пакетов читается один раз за жизнь SpringBoard из
  `/var/jb/var/lib/dpkg/status` (rootless) или `/var/lib/dpkg/status` (rootful).
- `ARCHS = arm64`: Linux-тулчейн CI не умеет новый arm64e ABI, arm64-бинарь
  грузится в arm64e-SpringBoard без проблем.
