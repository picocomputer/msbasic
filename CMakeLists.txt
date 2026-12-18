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

# The ROM. basic_rom(<target>) makes <target>.rp6502: start-up
# code at $0200 that reads -d<label>, the loader in the system page
# (src/system.inc), and the dialect images as named assets,
# dialect-<label>. The default dialect, 5, comes first, since the
# RIA searches named assets in order. Each dialect is assembled from the
# same source with a switch, then linked by tools/link_dialect.py
# so that it ends at the system page.
find_package(Python3 REQUIRED COMPONENTS Interpreter)

# Test builds. BASIC_CACHE_FRAMES caps the RAM frames the pager uses (0:
# all the free RAM; else at least 4), to test paging under pressure.
# BASIC_PAGER_TEST adds the statement PGT, which drives the pager
# (src/pgtest.s); such a build runs the cases in tests/pager, not the
# others (PGT's token moves the tokens after it).
set(BASIC_CACHE_FRAMES 0 CACHE STRING "Pager frames: 0 = all free RAM, else at least 4")
option(BASIC_PAGER_TEST "Add PGT and run tests/pager" OFF)
if(BASIC_PAGER_TEST)
    set(basic_pager_test 1)
else()
    set(basic_pager_test 0)
endif()
# BASIC_GRAPHICS builds the G dialects, 4G and 5G: the graphics build,
# with the VSYNC interrupt and the devices in XRAM (src/tick.s), and the
# screen and each mode's drawing code (src/gfx.s, src/gset.s). Its ROM
# has the same labels, 4 and 5, so a program's dialect line loads it,
# and for each dialect the drawing code of modes 1 to 12 as the assets
# dialect-<label>a to dialect-<label>l, which SCREEN reads.
# Such a build runs the cases in tests/cases and tests/g.
option(BASIC_GRAPHICS "Build the G dialects (graphics)" OFF)
if(BASIC_GRAPHICS)
    set(basic_graphics 1)
else()
    set(basic_graphics 0)
endif()

function(basic_rom target)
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
    set(out ${CMAKE_CURRENT_BINARY_DIR})
    foreach(label 5 4)
        set(lib dialect-${label})
        add_library(${lib} OBJECT src/msbasic.s)
        target_compile_options(${lib} PRIVATE
            "SHELL:--asm-define DIALECT=${label}"
            "SHELL:--asm-define CACHE_FRAMES=${BASIC_CACHE_FRAMES}"
            "SHELL:--asm-define PAGER_TEST=${basic_pager_test}"
            "SHELL:--asm-define GRAPHICS=${basic_graphics}"
            "SHELL:--asm-include-dir ${CMAKE_CURRENT_BINARY_DIR}"
        )
        add_dependencies(${lib} basic_version)
        set(image ${out}/dialect-${label}.bin)
        set(modes)
        if(BASIC_GRAPHICS)
            foreach(letter a b c d e f g h i j k l)
                list(APPEND modes ${image}.${letter})
            endforeach()
        endif()
        add_custom_command(
            OUTPUT ${image} ${modes}
            COMMAND ${CMAKE_COMMAND} -E make_directory ${out}
            COMMAND ${Python3_EXECUTABLE}
                ${CMAKE_CURRENT_SOURCE_DIR}/tools/link_dialect.py
                --ld65 ${CMAKE_LINKER}
                --cfg ${CMAKE_CURRENT_SOURCE_DIR}/src/dialect.cfg
                --out ${image}
                --map ${out}/dialect-${label}.map
                --dbg ${out}/dialect-${label}.dbg
                --cache-frames ${BASIC_CACHE_FRAMES}
                $<TARGET_OBJECTS:${lib}>
            DEPENDS ${lib} $<TARGET_OBJECTS:${lib}>
                src/dialect.cfg tools/link_dialect.py
            COMMAND_EXPAND_LISTS
            VERBATIM
        )
        rp6502_asset(${target} dialect-${label} ${image})
    endforeach()
    # Each G dialect's drawing code, a mode at a time (src/gfx.s SCREEN),
    # after the dialects, which the RIA finds first.
    if(BASIC_GRAPHICS)
        foreach(label 5 4)
            foreach(letter a b c d e f g h i j k l)
                rp6502_asset(${target} dialect-${label}${letter}
                    ${out}/dialect-${label}.bin.${letter})
            endforeach()
        endforeach()
    endif()
    rp6502_asset(${target} help src/help.txt)
    rp6502_byproduct(${target} RAM(0x0200) ${target}.0200)
    rp6502_byproduct(${target} RAM(0xFC80) ${target}.FC80)
    rp6502_executable(${target} RESET 0x0200)
endfunction()

basic_rom(basic)

# Tests: each tests/cases/**/name.bas (typed input) with name.out (what
# BASIC prints) is one test, run by tests/basic.py. Each tests/scripts/**/
# name.txt is an emulator script, for what typed lines can't do, such as
# Ctrl-C. Run them with ctest, or all at once with tests/basic.py.
if(BASIC_PAGER_TEST)
    set(basic_case_dir pager)
else()
    set(basic_case_dir cases)
endif()
file(GLOB_RECURSE basic_cases CONFIGURE_DEPENDS tests/${basic_case_dir}/*.bas)
if(BASIC_GRAPHICS)
    file(GLOB_RECURSE basic_g_cases CONFIGURE_DEPENDS tests/g/*.bas)
    list(APPEND basic_cases ${basic_g_cases})
endif()
# basic.<name> runs in dialect 4, basic5.<name> in dialect 5; a case that
# picks its own dialect (#! args -d<label>) runs once.
# The G build passes over the cases tests/g/skip.txt lists.
set(basic_skip)
if(BASIC_GRAPHICS)
    set(basic_skip --skip ${CMAKE_CURRENT_SOURCE_DIR}/tests/g/skip.txt)
endif()
foreach(case IN LISTS basic_cases)
    if(case MATCHES "/tests/g/")
        file(RELATIVE_PATH name ${CMAKE_CURRENT_SOURCE_DIR}/tests ${case})
    else()
        file(RELATIVE_PATH name ${CMAKE_CURRENT_SOURCE_DIR}/tests/${basic_case_dir} ${case})
    endif()
    string(REGEX REPLACE "\\.bas$" "" name ${name})
    string(REPLACE "/" "." name ${name})
    rp6502_test(NAME basic.${name} COMMAND tests/basic.py ${basic_skip} --case ${case}
        $<TARGET_PROPERTY:basic,RP6502_ROM>)
    file(STRINGS ${case} own REGEX "^#! (args .*-[dD]|default)")
    if(NOT own)
        rp6502_test(NAME basic5.${name} COMMAND tests/basic.py ${basic_skip} --dialect 5 --case ${case}
            $<TARGET_PROPERTY:basic,RP6502_ROM>)
    endif()
endforeach()
if(BASIC_PAGER_TEST)
    set(basic_scripts)
else()
    file(GLOB_RECURSE basic_scripts CONFIGURE_DEPENDS tests/scripts/*.txt)
endif()
if(BASIC_GRAPHICS)
    file(GLOB_RECURSE basic_g_scripts CONFIGURE_DEPENDS tests/gscripts/*.txt)
    list(APPEND basic_scripts ${basic_g_scripts})
endif()
foreach(script IN LISTS basic_scripts)
    if(script MATCHES "/tests/gscripts/")
        file(RELATIVE_PATH name ${CMAKE_CURRENT_SOURCE_DIR}/tests ${script})
    else()
        file(RELATIVE_PATH name ${CMAKE_CURRENT_SOURCE_DIR}/tests/scripts ${script})
    endif()
    string(REGEX REPLACE "\\.txt$" "" name ${name})
    string(REPLACE "/" "." name ${name})
    rp6502_test(NAME script.${name} COMMAND ${script}
        $<TARGET_PROPERTY:basic,RP6502_ROM>)
endforeach()

# float.<routine>.<size>: fp.s's routines, called in the built dialect 4 by a
# 65C02 emulator of the test's own and checked against quad precision
# (tests/float/ftest.cc). It is a program for this computer: without a g++
# that has libquadmath these tests are left out.
find_program(BASIC_HOST_CXX NAMES g++)
if(BASIC_HOST_CXX AND NOT BASIC_PAGER_TEST)
    set(ftest_src ${CMAKE_CURRENT_SOURCE_DIR}/tests/float/ftest.cc)
    execute_process(COMMAND ${BASIC_HOST_CXX} -std=gnu++17 -x c++ - -lquadmath
        -o ${CMAKE_CURRENT_BINARY_DIR}/ftest_try
        INPUT_FILE ${CMAKE_CURRENT_SOURCE_DIR}/tests/float/try.cc
        RESULT_VARIABLE ftest_no OUTPUT_QUIET ERROR_QUIET)
    if(ftest_no EQUAL 0)
        set(ftest ${CMAKE_CURRENT_BINARY_DIR}/ftest)
        add_custom_command(OUTPUT ${ftest}
            COMMAND ${BASIC_HOST_CXX} -O2 -std=gnu++17 -w ${ftest_src} -lquadmath -o ${ftest}
            DEPENDS ${ftest_src} tests/float/emu.h tools/fpconst/fp.h
            VERBATIM)
        add_custom_target(ftest_program ALL DEPENDS ${ftest})
        foreach(routine add sub mul div sqr sin cos tan atn log exp pow int cmp toint fromint pack read digits list)
            foreach(size single double)
                add_test(NAME float.${routine}.${size}
                    COMMAND ${ftest} ${CMAKE_CURRENT_BINARY_DIR}/dialect-4 ${routine} ${size})
            endforeach()
        endforeach()
        add_test(NAME float.convert
            COMMAND ${ftest} ${CMAKE_CURRENT_BINARY_DIR}/dialect-4 convert double)
    else()
        message(STATUS "No libquadmath: the float tests are left out")
    endif()
endif()

rp6502_web(basic CONFIG [[
    title: 'Microsoft BASIC',
    db: 'msbasic',
    footer: true,
]])
