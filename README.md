# everest-project-template

Шаблон приложения на [EVerest 2026.10.1](https://everest.github.io/release_2026_10_1/index.html).

Код пишется на x86_64 Linux. Готовые программы запускаются на плате ARM64 Linux. Своих модулей и станций в шаблоне нет: их добавляет проект.

| | |
|---|---|
| Ядро | `git_tag` ключа `everest-core` в [`dependencies.yaml`](dependencies.yaml) |
| Инструкция | [`docs/guides/build_and_cross.md`](docs/guides/build_and_cross.md) |
| Правила | [`AGENTS.md`](AGENTS.md) |

## Куда класть своё

| Путь | Что это |
|---|---|
| `modules/<Имя>/` | Модуль. В [`modules/CMakeLists.txt`](modules/CMakeLists.txt) нужна строка `ev_add_module(<Имя>)` |
| `interfaces/` | Свои интерфейсы. Сейчас каталог пуст |
| `config/config-<имя>.yaml` | Станция. `<имя>` становится именем процесса |
| `board.env` | Пользователь и адрес платы. В git не входит, образец — [`board.env.example`](board.env.example) |

Скрипты станцию не запускают. Они собирают проект и копируют на плату все `config/config-*.yaml`.

## Сборка

Команды из корня репозитория. Подготовка машины и sysroot — в [инструкции](docs/guides/build_and_cross.md).

Пути и значения по умолчанию лежат в `scripts/paths.sh`. Этот файл не запускают. Свои значения пишут в `board.env`.

```bash
./scripts/build-core.sh --host
./scripts/build-project.sh --host
```

Кросс и выкладка:

```bash
./scripts/build-core.sh --target
./scripts/build-project.sh --target
./scripts/deploy-project.sh
```

Локальный запуск, когда станция уже есть. Нужен MQTT на `localhost:1883`.

```bash
./build/run-scripts/run-<имя>.sh
```
