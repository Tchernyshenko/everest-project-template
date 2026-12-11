# Каждая config-<имя>.yaml — отдельная станция.
# Скрипт хоста появляется при конфигурации: build/run-scripts/run-<имя>.sh
file(GLOB station_configs CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/config-*.yaml")
foreach(config_path ${station_configs})
    get_filename_component(config_file "${config_path}" NAME_WE)
    string(REGEX REPLACE "^config-" "" config_name "${config_file}")
    generate_config_run_script(CONFIG "${config_name}")
endforeach()
