# ARM64 Linux (aarch64-linux-gnu).
# Заголовки и библиотеки — из sysroot целевой платы.
# Версия кросс-компилятора берётся по libstdc++ в sysroot (usr/include/c++/<N>):
# нужен пакет g++-<N>-aarch64-linux-gnu. Переопределение: AARCH64_GCC_VERSION.
# -nostdinc обязателен: кросс-gcc хоста даже с --sysroot ищет заголовки в /usr/aarch64-linux-gnu.
# Не передавайте -DCMAKE_C_FLAGS / -DCMAKE_CXX_FLAGS: они заменят флаги отсюда.
# Свои флаги задавайте через CFLAGS / CXXFLAGS или target_compile_options.
#
# Настройки (-D или переменная окружения, значения по умолчанию как в scripts/.lib/paths.sh):
#   EVEREST_WORKSPACE    $HOME/Everest
#   SYSROOT              $EVEREST_WORKSPACE/sysroots/aarch64
#   AARCH64_GCC_VERSION  по sysroot
#   AARCH64_MCPU         не задан (базовый ARM64)

set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(_triplet aarch64-linux-gnu)

# -D имеет приоритет над окружением.
foreach(_var EVEREST_WORKSPACE SYSROOT AARCH64_GCC_VERSION AARCH64_MCPU)
    if(NOT ${_var} AND NOT "$ENV{${_var}}" STREQUAL "")
        set(${_var} "$ENV{${_var}}")
    endif()
endforeach()
# Чтобы -D доходили до проверочных сборок CMake (try_compile).
set(CMAKE_TRY_COMPILE_PLATFORM_VARIABLES EVEREST_WORKSPACE SYSROOT AARCH64_GCC_VERSION AARCH64_MCPU)

if(NOT EVEREST_WORKSPACE)
    if("$ENV{HOME}" STREQUAL "")
        message(FATAL_ERROR "Не задан EVEREST_WORKSPACE и нет HOME.")
    endif()
    set(EVEREST_WORKSPACE "$ENV{HOME}/Everest")
endif()
if(NOT SYSROOT)
    set(SYSROOT "${EVEREST_WORKSPACE}/sysroots/aarch64")
endif()

# Sysroot вне дерева исходников: иначе CMake отвергает пути в INTERFACE_INCLUDE_DIRECTORIES.
# .complete пишет съём в самом конце.
if(NOT EXISTS "${SYSROOT}/.complete")
    message(FATAL_ERROR
            "Нет готового sysroot платы: ${SYSROOT}\n"
            "С ноутбука: ./scripts/build-everest.sh --target")
endif()

if(NOT AARCH64_GCC_VERSION)
    file(GLOB _versions RELATIVE "${SYSROOT}/usr/include/c++" "${SYSROOT}/usr/include/c++/*")
    if(NOT _versions)
        message(FATAL_ERROR "В sysroot нет usr/include/c++: поставьте libstdc++-dev на плате.")
    endif()
    list(SORT _versions COMPARE NATURAL ORDER DESCENDING)
    list(GET _versions 0 AARCH64_GCC_VERSION)
endif()

set(CMAKE_C_COMPILER ${_triplet}-gcc-${AARCH64_GCC_VERSION})
set(CMAKE_CXX_COMPILER ${_triplet}-g++-${AARCH64_GCC_VERSION})
set(CMAKE_STRIP ${_triplet}-strip CACHE FILEPATH "aarch64 strip")

set(CMAKE_SYSROOT "${SYSROOT}")
set(CMAKE_LIBRARY_ARCHITECTURE ${_triplet})
message(STATUS "aarch64: SYSROOT=${SYSROOT}, gcc ${AARCH64_GCC_VERSION}")

# --- флаги компилятора / линкера ---------------------------------------------
execute_process(
        COMMAND ${CMAKE_C_COMPILER} -print-file-name=include
        OUTPUT_VARIABLE _gcc_include
        OUTPUT_STRIP_TRAILING_WHITESPACE
        RESULT_VARIABLE _gcc_rc
)
if(NOT _gcc_rc EQUAL 0)
    message(FATAL_ERROR "Нет ${CMAKE_C_COMPILER}: sudo apt install g++-${AARCH64_GCC_VERSION}-${_triplet}")
endif()

set(_lib "${SYSROOT}/usr/lib/${_triplet}")
set(_common "-B${_lib}/")
if(AARCH64_MCPU)
    if(NOT AARCH64_MCPU MATCHES "^[A-Za-z0-9._+-]+$")
        message(FATAL_ERROR "Плохое значение AARCH64_MCPU: ${AARCH64_MCPU}")
    endif()
    string(APPEND _common " -mcpu=${AARCH64_MCPU}")
endif()

set(_inc "${SYSROOT}/usr/include")
set(_cxx "${_inc}/c++/${AARCH64_GCC_VERSION}")
# C++-заголовки раньше C: cstdlib делает include_next на stdlib.h платы.
set(_c_includes "-isystem ${_gcc_include} -isystem ${_inc}/${_triplet} -isystem ${_inc}")
set(CMAKE_C_FLAGS_INIT "${_common} -nostdinc ${_c_includes}")
set(CMAKE_CXX_FLAGS_INIT
        "${_common} -nostdinc -nostdinc++ -isystem ${_cxx} -isystem ${_inc}/${_triplet}/c++/${AARCH64_GCC_VERSION} -isystem ${_cxx}/backward ${_c_includes}")
# libstdc++.so платы лежит в каталоге её gcc, кросс-компилятор туда сам не заглядывает
# и берёт свою libstdc++ с ноутбука (ошибки вида undefined reference ...@GLIBC_2.38).
set(_target_gcc_lib "${SYSROOT}/usr/lib/gcc/${_triplet}/${AARCH64_GCC_VERSION}")
if(NOT EXISTS "${_target_gcc_lib}/libstdc++.so")
    message(FATAL_ERROR
            "Нет ${_target_gcc_lib}/libstdc++.so: поставьте на плате libstdc++-${AARCH64_GCC_VERSION}-dev "
            "и снимите sysroot заново.")
endif()
foreach(_kind EXE SHARED MODULE)
    set(CMAKE_${_kind}_LINKER_FLAGS_INIT "-L${_target_gcc_lib} -L${_lib} -L${SYSROOT}/lib/${_triplet}")
endforeach()

set(CMAKE_FIND_ROOT_PATH "${SYSROOT}" CACHE PATH "Find root is the board sysroot" FORCE)
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
# BOTH: everest-cmake и хостовый Python лежат вне sysroot. ONLY их спрячет.
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE BOTH)

# pkg-config должен смотреть в sysroot, иначе найдёт x86-библиотеки хоста.
set(ENV{PKG_CONFIG_DIR} "")
set(ENV{PKG_CONFIG_LIBDIR}
        "${SYSROOT}/usr/lib/aarch64-linux-gnu/pkgconfig:${SYSROOT}/usr/lib/pkgconfig:${SYSROOT}/usr/share/pkgconfig")
set(ENV{PKG_CONFIG_SYSROOT_DIR} "${SYSROOT}")

# edm и ev-cli — хостовый CPython (в бинарник платы не идёт). Пути берём у python3 ноутбука.
execute_process(
        COMMAND python3 -c "import sysconfig; print(sysconfig.get_path('include'))"
        OUTPUT_VARIABLE _aarch64_python_include
        OUTPUT_STRIP_TRAILING_WHITESPACE
        RESULT_VARIABLE _aarch64_python_include_rc
)
execute_process(
        COMMAND python3 -c "import sysconfig, os; print(sysconfig.get_config_var('LIBDIR') + '/libpython' + sysconfig.get_config_var('LDVERSION') + '.so')"
        OUTPUT_VARIABLE _aarch64_python_library
        OUTPUT_STRIP_TRAILING_WHITESPACE
        RESULT_VARIABLE _aarch64_python_library_rc
)
if(NOT _aarch64_python_include_rc EQUAL 0 OR NOT EXISTS "${_aarch64_python_include}")
    message(FATAL_ERROR "Не удалось получить Python3 include через python3 (нужен хостовый CPython).")
endif()
if(NOT _aarch64_python_library_rc EQUAL 0 OR NOT EXISTS "${_aarch64_python_library}")
    message(FATAL_ERROR "Не удалось получить Python3 library через python3: ${_aarch64_python_library}")
endif()
set(Python3_INCLUDE_DIR "${_aarch64_python_include}" CACHE PATH "Host CPython headers for ev-cli" FORCE)
set(Python3_LIBRARY "${_aarch64_python_library}" CACHE FILEPATH "Host libpython for ev-cli" FORCE)
