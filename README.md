# ayonelnx/tweaks

Все мои твики для jailbreak в одном репозитории + автоматический APT-репозиторий для Sileo.

Поддержка iOS:

- **rootless** (`iphoneos-arm64`) — iOS 15+: Dopamine, palera1n rootless;
- **rootful** (`iphoneos-arm`) — iOS 14+: palera1n rootful (iOS 15), checkra1n, unc0ver.

CI собирает **оба варианта** каждого твика, и Sileo сам отдаёт пользователю совместимый.

> **Источник для Sileo:** **Ayplane** — `https://ayone.is-a.dev/repo-sileo/`

## Структура

```
.
├── .github/workflows/build.yml   # CI: сборка Theos + публикация APT-репозитория
├── assets/                       # иконка источника (RepoIcon.png / @2x.png)
├── scripts/
│   ├── build.sh                  # собирает все tweaks/*/
│   └── make-repo.sh              # генерирует Packages*, Release, index.html, иконку
└── tweaks/
    ├── HyperLockClock/           # часы: Avenir, жирные, по центру + дата
    │   ├── Tweak.x
    │   ├── Makefile
    │   ├── control
    │   └── HyperLockClock.plist
    └── TerminfoOS/               # fastfetch-виджет (тёмный «терминал»)
        ├── Tweak.x
        ├── Makefile
        ├── control
        └── TerminfoOS.plist
```

Оба твика живут на одном `SBFLockScreenDateView` и не мешают друг другу:
system-метки нейтрализуются обоими, а свои label'ы помечены тегами ≥ 9000
(часы — 9001/9002, терминал — 9100) и не прячутся. TerminfoOS размещает блок
под датой часов, если HyperLockClock установлен.

## Локальная сборка

Нужен [Theos](https://theos.dev/docs/Installation-Linux).

```sh
# все твики, обе схемы сразу (rootless + rootful)
./scripts/build.sh

# один твик, rootless (iOS 15+)
make -C tweaks/TerminfoOS package FINALPACKAGE=1

# один твик, rootful (iOS 14+, включая iOS 15 rootful)
make -C tweaks/TerminfoOS package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=

# собрать APT-репозиторий локально из уже собранных .deb
./scripts/make-repo.sh debs repo
```

## CI и публикация

Каждый push в `main` запускает workflow `build.yml`:

1. ставит Theos (или восстанавливает из кэша: toolchain + SDK);
2. собирает все твики в `.deb` — в обеих схемах (rootless + rootful);
3. генерирует flat APT-репозиторий: `debs/`, `Packages`, `Packages.bz2`, `Packages.gz`, плюс `Release` (его Sileo запрашивает обязательно — там же `Origin: Ayplane`, имя источника в Sileo) и `index.html` с иконкой;
4. складывает его в GitHub Release `apt` этого репозитория (артефакт `apt-repo.zip`).

Дальше включается **отдельный репозиторий [`ayonelnx/repo-sileo`](https://github.com/ayonelnx/repo-sileo)**: его workflow раз в 5 минут забирает `apt-repo.zip` из релиза, коммитит содержимое в `main` и публикует через **GitHub Pages** (без CNAME, без секретов — только публичный релиз и собственный `GITHUB_TOKEN`). Оттуда раздаётся APT-репозиторий.

Прогон на `pull_request` только собирает, но не публикует.

### Как добавить новый твик

1. Создай папку `tweaks/<ИмяТвика>/` с `Makefile`, `control`, `Tweak.x` и `<ИмяТвика>.plist`.
2. Задеплой изменения в `main` — CI соберёт твик и выложит его в APT-репозиторий.
3. При изменении твика поднимай `Version` в `control`, иначе Sileo не увидит обновление.

## Заметки

- `ARCHS = arm64`: Linux-тулчейн не умеет новый arm64e ABI (iOS 14+), а собирать arm64e «со старым ABI» для релиза нельзя. arm64-бинарь при этом грузится в arm64e-процессах (SpringBoard и т.д.) без проблем. Нужен arm64e — собирай на macOS или конвертируй через [allemande](https://github.com/p0358/allemande).
- В `control` архитектура указывается как `iphoneos-arm` (rootful): для rootless-сборки Theos сам принудительно подставляет `iphoneos-arm64`. Оба `.deb` лежат в репозитории под одним именем пакета — менеджер пакетов показывает только совместимый.
- Каждый `.deb` и весь сгенерированный репозиторий сохраняются как артефакты GitHub Actions (Actions → последний прогон → Artifacts).
- Первый прогон долгий (скачивается toolchain + SDK), дальше Theos берётся из кэша.
