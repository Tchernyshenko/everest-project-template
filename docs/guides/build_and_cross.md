# Сборка и выкладка

Host собирает EVerest и этот репозиторий. Target — ARM64 Linux — запускает уже собранные программы. Команды ниже — из корня репозитория, кроме клонирования исходников EVerest.

Релиз приложения — `git_tag` ключа `everest-core` в `dependencies.yaml`. Сейчас это `2026.10.1`. Документация релиза: [EVerest 2026.10.1](https://everest.github.io/release_2026_10_1/index.html).

В шаблоне нет своих модулей и нет `config/config-*.yaml`. Каталог `interfaces/` пуст. Станция появляется, когда проект добавляет модуль и конфиг. Имя станции — часть имени файла после `config-`. Скрипты копируют все такие файлы и ни один не запускают.

## 1. Исходники

Каталог исходников — `~/Everest/EVerest-<git_tag>`. CMake-проект внутри называется `everest-core`, отдельного репозитория с таким именем нет. `everest-cmake` тега `v0.9.0` лежит рядом: CMake ищет `../everest-cmake`.

Другой релиз — поменяйте `git_tag`. Скрипты откроют `~/Everest/EVerest-<git_tag>`. Окружение и `board.env` перекрывают этот выбор переменными `EVEREST_VERSION` или `EVEREST_CORE_SRC`.

```bash
mkdir -p ~/Everest
git clone --branch 2026.10.1 https://github.com/EVerest/EVerest.git \
    ~/Everest/EVerest-2026.10.1
git clone --branch v0.9.0 https://github.com/EVerest/everest-cmake.git \
    ~/Everest/everest-cmake
```

## 2. Подготовка host

```bash
sudo apt install -y \
  build-essential cmake ninja-build git rsync pkg-config \
  python3 python3-pip python3-venv \
  libboost-all-dev libssl-dev libsqlite3-dev \
  libcap-dev libevent-dev libpcap-dev libsystemd-dev \
  g++-<N>-aarch64-linux-gnu
```

```bash
aarch64-linux-gnu-g++-<N> --version
```

`<N>` — каталог `usr/include/c++/<N>` на target. После съёма sysroot скрипт берёт его из `~/Everest/sysroots/aarch64/usr/include/c++`. Метапакет `g++-aarch64-linux-gnu` может поставить другой мажор, чем на target.

Для запуска на host нужен MQTT-брокер на `localhost:1883`. Менеджер EVerest без него не поднимается.

## 3. Подготовка target

На target должны стоять библиотеки и заголовки, из которых собирается sysroot:

```bash
sudo apt install -y \
  libc6-dev libstdc++-<N>-dev libssl-dev libsqlite3-dev libsystemd-dev \
  zlib1g-dev libboost-all-dev libcap-dev libevent-dev libpcap-dev
```

`libstdc++-<N>-dev` — той же мажорной версии, что кросс-компилятор. Если apt отвечает `held broken packages`, hold со всего образа не снимают. Уже установленные пакеты той же версии, что библиотеки на target, оставляют. Из списка ставят только то, чего ещё нет, с `--no-upgrade`.

На host скопируйте пример и впишите пользователя и адрес. Файл в корне репозитория и в git не входит.

```bash
cp board.env.example board.env
```

```bash
BOARD_USER=<пользователь>
BOARD_HOST=<адрес>
```

Скрипты ходят на `<пользователь>@<адрес>`. Каталог на плате — `/home/<пользователь>/Everest/EVerest-<git_tag>`. Для пользователя `root` это `/root/Everest/EVerest-<git_tag>`. Конфиги и `run-station.sh` лежат в `custom-modules` внутри этого каталога.

Ключ ставится один раз:

```bash
ssh-copy-id <пользователь>@<адрес>
ssh <пользователь>@<адрес>
```

Если ключ поставить нельзя, раскомментируйте `BOARD_SSH_PASSWORD` в `board.env`. Пока пароль задан, скрипты входят паролем и ключ не используют. Значения в `board.env` простые, без `${...}`.

## 4. Сборка EVerest

### 4.1. `--host`

```bash
./scripts/build-everest.sh --host
```

Установка попадает в `~/Everest/EVerest-<git_tag>/build/dist`. Там же появляется venv с `edm` и `ev-cli`.

Проверка. В строке есть `everest-framework`:

```bash
~/Everest/EVerest-<git_tag>/build/dist/bin/manager --version
```

### 4.2. `--target`

Нужны `board.env` и рабочий SSH. Первый запуск забирает с target библиотеки и заголовки в `~/Everest/sysroots/aarch64`. Следующий запуск этот каталог использует снова.

```bash
./scripts/build-everest.sh --target
```

Проверка. В выводе есть `ARM aarch64`:

```bash
file ~/Everest/EVerest-<git_tag>/build-aarch64/lib/everest/framework/src/manager
```

| Флаг | Что делает |
|---|---|
| `-c`, `--clean` | Собирает каталог заново. `venv` остаётся |
| `-j N`, `--jobs N` | Число потоков |
| `--refresh-sysroot` | Вместе с `--target`: снять sysroot заново. Без `--target` флаг пропускается |

## 5. Свой модуль и станция

Модуль — каталог `modules/<Имя>/` с `manifest.yaml`. В `modules/CMakeLists.txt` добавьте `ev_add_module(<Имя>)`. Имя не начинается с `Py`.

Интерфейс проекта — файл или каталог в `interfaces/`. Пока каталог пуст, `ev-cli` этот шаг пропускает.

Станция — `config/config-<имя>.yaml`. При конфигурации CMake появляется `build/run-scripts/run-<имя>.sh`.

`./scripts/build-project.sh` для каждого каталога в `modules/` вызывает `ev-cli module create`. Уже написанные тела обработчиков команда не затирает. После правки `manifest.yaml` снова запустите сборку `--host`. В сгенерированных файлах правки только внутри блоков `ev@...`.

## 6. Сборка проекта

### 6.1. `--host`

Этот шаг нужен до выкладки: `deploy-project.sh` берёт схемы из `build/dist/share/everest`.

```bash
./scripts/build-project.sh --host
```

Пока в `config/` нет `config-*.yaml`, скрипт запуска не появляется. Когда файл есть, станцию запускают вручную. Остановка: Ctrl+C.

```bash
./build/run-scripts/run-<имя>.sh
```

### 6.2. `--target`

Сначала должен пройти шаг 4.2. Собираются каталоги из `modules/` и модули EVerest, названные в `config/config-*.yaml`.

```bash
./scripts/build-project.sh --target
```

Проверка, когда свой модуль уже есть. В выводе есть `ARM aarch64`:

```bash
file ./build-aarch64/modules/<Имя>/<Имя>
```

| Флаг | Что делает |
|---|---|
| `--host` | Сборка в `build/`. Это режим по умолчанию |
| `--target` | Сборка в `build-aarch64/` |
| `-g`, `--gen-only` | Только `ev-cli` |
| `-b`, `--build-only` | Только CMake, без `ev-cli` |
| `-c`, `--clean` | Собирает каталог заново. `venv` остаётся |
| `-j N` | Число потоков |

## 7. Выкладка

Запускается на host. До неё нужны шаг 4.2, шаг 6.1 и шаг 6.2. Хотя бы один `config/config-*.yaml` обязателен, иначе скрипт останавливается.

```bash
./scripts/deploy-project.sh
```

Скрипт копирует `manager` и собранные с ядром `libframework`, `libfmt`, `libdate-tz`, `libeverest_api_types`, `libeverest_io` (имена без зашитой версии), схемы, `default_logging.cfg`, все `config/config-*.yaml` и `run-station.sh`. Станцию он не запускает.

В начале выкладки на target проверяются архитектура и версия. В выводе есть `ARM aarch64` и `everest-framework`.

Повторный запуск на target делает человек, без новой выкладки:

```bash
/home/<пользователь>/Everest/EVerest-<git_tag>/custom-modules/run-station.sh <имя>
```

## 8. Где что лежит

Host:

```text
~/Everest/
├── EVerest-<git_tag>/
│   ├── build/                 # ./scripts/build-everest.sh --host
│   │   └── dist/              # manager и библиотеки host
│   └── build-aarch64/         # ./scripts/build-everest.sh --target
├── everest-cmake/             # тег v0.9.0
├── cpm-source-cache/
└── sysroots/aarch64/
```

В репозитории:

```text
modules/                       # пока пусто, кроме CMakeLists.txt
interfaces/                    # пока пусто
config/                        # config-<имя>.yaml добавляет проект
cmake/toolchain-aarch64.cmake
board.env                      # не в git
build/dist/share/everest/      # схемы для выкладки
build/run-scripts/run-<имя>.sh
build-aarch64/                 # проект target
```

Target:

```text
/home/<пользователь>/Everest/EVerest-<git_tag>/
├── bin/manager                # обёртка, рядом manager.bin
├── lib/                       # libframework, libeverest_api_types, libeverest_io, libfmt, libdate-tz
├── share/everest/
├── libexec/everest/modules/
└── custom-modules/            # config-*.yaml и run-station.sh
```

## 9. CLion

В `CMakePresets.json` два профиля на toolchain с именем **Everest toolchain**. `host` собирает в `build/`. `aarch64` собирает в `build-aarch64/` и берёт sysroot `~/Everest/sysroots/aarch64`.

Файл окружения этого тулчейна — [`scripts/.lib/everest_toolchain.env.sh`](../../scripts/.lib/everest_toolchain.env.sh). В CLion: Settings → Build, Execution, Deployment → Toolchains → Everest toolchain → Environment, путь к этому файлу в каталоге проекта. Скрипт ставит в `PATH` venv ядра этого релиза, `~/Everest/EVerest-<git_tag>/build/venv`: оттуда берутся `edm` и `ev-cli`.

Кнопка Run вызывает `scripts/.lib/clion_run.sh`. Скрипт читает выбранный профиль из `.idea/workspace.xml`. Профиль `host` ставит сборку в `build/dist`. Профиль `aarch64` копирует на target модули и все `config/config-*.yaml`. Станцию кнопка не запускает.

## 10. Каждый день

| Задача | Команды |
|---|---|
| Проверить правку на host | `./scripts/build-project.sh --host`, затем `./build/run-scripts/run-<имя>.sh` |
| Выложить правку на target | `./scripts/build-project.sh --target`, затем `./scripts/deploy-project.sh` |
| На target обновились пакеты | `./scripts/build-everest.sh --target --refresh-sysroot`, затем проект `--target` и deploy |
| Собрать EVerest заново | `./scripts/build-everest.sh --host -c` или `--target -c` |

## 11. Если не запустилось

| Что видно | Что сделать |
|---|---|
| `нет aarch64-linux-gnu-g++-<N>` | `sudo apt install g++-<N>-aarch64-linux-gnu`. `<N>` — каталог `usr/include/c++/<N>` в sysroot |
| `нет готового sysroot` или ошибки include при `--target` | Проверьте SSH и `./scripts/build-everest.sh --target`. После смены пакетов на target: `--target --refresh-sysroot` |
| Ошибка в `unique_ptr.h` | Поставьте g++ той же мажорной версии, что `libstdc++` на target. Заголовок не правят |
| SSH на target не пускает | `BOARD_USER` и `BOARD_HOST` в `board.env`, затем `ssh <пользователь>@<адрес>` |
| `edm не найден` | Сначала `./scripts/build-everest.sh --host` |
| `edm` старее, чем требует ядро | Файл окружения тулчейна — `scripts/.lib/everest_toolchain.env.sh` этого проекта. Сбросьте кэш CMake и сконфигурируйте снова |
| `нет .../share/everest` | Сначала `./scripts/build-project.sh --host` |
| `нет config/config-*.yaml` | Добавьте станцию. Без неё выкладка не идёт |
| `libdate-tz.so: No such file` | Повторите `./scripts/deploy-project.sh` |
| `manager` на target другой архитектуры | `./scripts/build-everest.sh --target`, затем deploy |
| На host модули не поднимаются | Запустите брокер на `localhost:1883` и снова `./build/run-scripts/run-<имя>.sh` |
