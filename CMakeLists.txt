cmake_minimum_required(VERSION 3.28)

include(${CMAKE_CURRENT_LIST_DIR}/tools/rp6502.cmake)

project(MSBASIC-RP6502 ASM)

# The version in the banner, as the rp6502 firmware does it: a release
# passes -DBASIC_VERSION=<v>, a CI build -DBASIC_CI=<run id>, and a
# developer's build gets the time it was built. The two are dropped from
# the cache so a later configure without them does not reuse them.
set(basic_version_value "${BASIC_VERSION}")
set(basic_ci_value "${BASIC_CI}")
unset(BASIC_VERSION CACHE)
unset(BASIC_CI CACHE)
set(version_inc ${CMAKE_CURRENT_BINARY_DIR}/version.inc)
set(version_cmd ${CMAKE_COMMAND} -DOUT=${version_inc}
    "-DVERSION=${basic_version_value}" "-DCI=${basic_ci_value}"
    -P ${CMAKE_CURRENT_SOURCE_DIR}/tools/version.cmake)
execute_process(COMMAND ${version_cmd})
add_custom_target(basic_version ALL COMMAND ${version_cmd}
    BYPRODUCTS ${version_inc} VERBATIM)
set_source_files_properties(src/msbasic.s PROPERTIES OBJECT_DEPENDS ${version_inc})

# The ROMs. basic_rom(<target> <extras>) makes <target>.rp6502: start-up
# code at $0200 that reads -d<label>, the loader in the system page
# (src/system.inc), and the four dialect images as named assets,
# dialect-<label>.bin. The default dialect, 5S, comes first, since the
# RIA searches named assets in order. Each dialect is assembled from the
# same source with three switches, then linked by tools/link_dialect.py
# so that it ends at the system page.
#
# basic.rp6502 is the one that ships (EXTRAS=0). basic-extras.rp6502 has
# EXTRAS=1: PEEK, POKE, DEF SEG and AUTO, an unofficial build for
# experiments. It is built and tested (ctest), but never packaged: no web
# page, no release file. Its images, .dbg and .map are in its own folder,
# build/.../basic-extras, beside its ROM.
find_package(Python3 REQUIRED COMPONENTS Interpreter)
function(basic_rom target extras)
    add_executable(${target})
    target_link_options(${target} PRIVATE
        -C ${CMAKE_CURRENT_SOURCE_DIR}/src/boot.cfg
    )
    set_target_properties(${target} PROPERTIES
        LINK_DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/src/boot.cfg
    )
    target_sources(${target} PRIVATE
        src/boot.s
    )
    if(extras)
        set(out ${CMAKE_CURRENT_BINARY_DIR}/${target})
        set(prefix ${target}-)
    else()
        set(out ${CMAKE_CURRENT_BINARY_DIR})
        set(prefix "")
    endif()
    foreach(label 5S 5D 4S 4D)
        string(SUBSTRING ${label} 0 1 dialect)
        if(label MATCHES "D$")
            set(doubles 1)
        else()
            set(doubles 0)
        endif()
        set(lib ${prefix}dialect-${label})
        add_library(${lib} OBJECT src/msbasic.s)
        target_compile_options(${lib} PRIVATE
            "SHELL:--asm-define DIALECT=${dialect}"
            "SHELL:--asm-define DOUBLES=${doubles}"
            "SHELL:--asm-define EXTRAS=${extras}"
            "SHELL:--asm-include-dir ${CMAKE_CURRENT_BINARY_DIR}"
        )
        add_dependencies(${lib} basic_version)
        set(image ${out}/dialect-${label}.bin)
        add_custom_command(
            OUTPUT ${image}
            COMMAND ${CMAKE_COMMAND} -E make_directory ${out}
            COMMAND ${Python3_EXECUTABLE}
                ${CMAKE_CURRENT_SOURCE_DIR}/tools/link_dialect.py
                --ld65 ${CMAKE_LINKER}
                --cfg ${CMAKE_CURRENT_SOURCE_DIR}/src/dialect.cfg
                --top 0xFC80
                --out ${image}
                --map ${out}/dialect-${label}.map
                --dbg ${out}/dialect-${label}.dbg
                $<TARGET_OBJECTS:${lib}>
            DEPENDS ${lib} $<TARGET_OBJECTS:${lib}>
                src/dialect.cfg tools/link_dialect.py
            COMMAND_EXPAND_LISTS
            VERBATIM
        )
        rp6502_asset(${target} dialect-${label}.bin ${image})
    endforeach()
    rp6502_asset(${target} help src/help.txt)
    rp6502_byproduct(${target} RAM(0x0200) ${target}.0200)
    rp6502_byproduct(${target} RAM(0xFC80) ${target}.FC80)
    rp6502_executable(${target} RESET 0x0200)
endfunction()

basic_rom(basic 0)
basic_rom(basic-extras 1)

# Tests: each tests/cases/**/name.bas (typed input) with name.out (what
# BASIC prints) is one test, run by tests/basic.py. Each tests/scripts/**/
# name.txt is an emulator script, for what typed lines can't do, such as
# Ctrl-C. Run them with ctest, or all at once with tests/basic.py. A case
# marked "#! extras" and the scripts in tests/scripts/extras run on
# basic-extras.rp6502; a case marked "#! extras 4" or "#! extras 5" runs
# on basic.rp6502 and is skipped (exit code 77) when it starts in that
# dialect.
file(GLOB_RECURSE basic_cases CONFIGURE_DEPENDS tests/cases/*.bas)
foreach(case IN LISTS basic_cases)
    file(RELATIVE_PATH name ${CMAKE_CURRENT_SOURCE_DIR}/tests/cases ${case})
    string(REGEX REPLACE "\\.bas$" "" name ${name})
    string(REPLACE "/" "." name ${name})
    file(STRINGS ${case} extras REGEX "^#! extras$")
    if(extras)
        set(rom basic-extras)
    else()
        set(rom basic)
    endif()
    rp6502_test(NAME basic.${name} COMMAND tests/basic.py --case ${case}
        $<TARGET_PROPERTY:${rom},RP6502_ROM>)
    set_tests_properties(basic.${name} PROPERTIES SKIP_RETURN_CODE 77)
endforeach()
file(GLOB_RECURSE basic_scripts CONFIGURE_DEPENDS tests/scripts/*.txt)
foreach(script IN LISTS basic_scripts)
    file(RELATIVE_PATH name ${CMAKE_CURRENT_SOURCE_DIR}/tests/scripts ${script})
    string(REGEX REPLACE "\\.txt$" "" name ${name})
    string(REPLACE "/" "." name ${name})
    if(name MATCHES "^extras\\.")
        set(rom basic-extras)
    else()
        set(rom basic)
    endif()
    rp6502_test(NAME script.${name} COMMAND ${script}
        $<TARGET_PROPERTY:${rom},RP6502_ROM>)
endforeach()

rp6502_web(basic CONFIG [[
    title: 'Microsoft BASIC',
    db: 'msbasic',
    footer: true,
]])
