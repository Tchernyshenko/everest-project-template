# everest-project-template

Шаблон приложения на EVerest 2026.10.1. Разработка на x86_64 Linux, запуск на плате ARM64 Linux.

Своих модулей и станций в шаблоне нет. Модуль — каталог `modules/<Имя>/` и строка `ev_add_module` в `modules/CMakeLists.txt`. Станция — `config/config-<имя>.yaml`.

Плата задаётся в `board.env`. Образец — `board.env.example`: пользователь и адрес пустые, файл в git не входит.

Скрипты станцию не запускают. Они собирают проект и копируют на плату все `config/config-*.yaml`.

Сборка и выкладка: [docs/guides/build_and_cross.md](docs/guides/build_and_cross.md).
