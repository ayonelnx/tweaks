# HyperLock Clock

Твик для SpringBoard: часы на экране блокировки шрифтом **Avenir**, жирные, по центру, под ними — дата. В духе HyperOS 3/4.

## Поддержка

| Схема | Архитектура | iOS | Джейлбрейки |
|---|---|---|---|
| rootless (по умолчанию) | `iphoneos-arm64` | 15.0+ | Dopamine, palera1n rootless |
| rootful | `iphoneos-arm` | 14.0+ | palera1n rootful (iOS 15), checkra1n, unc0ver |

## Что делает

- Берёт стандартный `SBFLockScreenDateView` (часы на экране блокировки).
- Ставит часам шрифт `AvenirNext-Bold` (fallback: `Avenir-Heavy`, затем системный bold), выравнивание по центру.
- Прячет системную строку с датой/будильником и рисует свою: `AvenirNext-Medium`, по центру, сразу под часами.
- Дата — системный локализованный формат (Medium), обновляется автоматически.

## Сборка (Theos)

```sh
# rootless (iOS 15+) — режим по умолчанию
make package FINALPACKAGE=1

# rootful (iOS 14+, включая iOS 15 rootful)
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=
```

Установка на устройство по SSH: `make install FINALPACKAGE=1`.
Или скопировать `.deb` вручную и открыть его в **Sileo**.

После установки SpringBoard перезапустится сам (`INSTALL_TARGET_PROCESSES`).

В этом репозитории твик собирается автоматически через CI и публикуется в
`https://ayone.is-a.dev/repo-sileo/` — см. корень репозитория.

## Примечания

- Если захотите другую дату — поменяйте `formatter.dateStyle` в `Tweak.x` (`NSDateFormatterFullStyle`, `LongStyle` и т.д.).
- Размер шрифта даты считается как `18%` от размера шрифта часов (в пределах 12–22 pt).
- `ARCHS = arm64`: Linux-тулчейн CI не умеет новый arm64e ABI, arm64-бинарь грузится в arm64e-SpringBoard без проблем.
