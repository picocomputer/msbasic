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

# Test builds, each with a preset (CMakePresets.json): cc65/TestPager,
# cc65/TestZeroPage and cc65/TestLowCache. BASIC_CACHE_FRAMES caps the RAM frames the pager uses (0:
# all the free RAM; else at least 4), to test paging under pressure
# (cc65/TestLowCache).
# BASIC_PAGER_TEST adds the statement PGT, which drives the pager
# (src/pgtest.s; cc65/TestPager); such a build runs the cases in tests/pager, not the
# others (PGT's token moves the tokens after it).
set(BASIC_CACHE_FRAMES 0 CACHE STRING "Pager frames: 0 = all free RAM, else at least 4")
option(BASIC_PAGER_TEST "Add PGT and run tests/pager" OFF)
if(BASIC_PAGER_TEST)
    set(basic_pager_test 1)
else()
    set(basic_pager_test 0)
endif()
# BASIC_SCRATCH_CHECK adds the check of zero page's scratch run
# (src/ram.s, src/scheck.s; cc65/TestZeroPage): who holds each byte, a stop ("?Scratch",
# then an error) when two meet, and junk wherever the bytes are dead,
# seeded by BASIC_SCRATCH_JUNK (1 to 255; 0 puts none in, at the same
# speed). Such a build runs the cases slower: their time limits are
# multiplied (tests/basic.py --slow), and the few whose answers depend on
# BASIC's speed are left out (tests/testzeropage.skip, and the script
# gscripts/break-events, whose Ctrl-C then lands in the handler), as are
# the float tests, which call routines with no BASIC around them.
option(BASIC_SCRATCH_CHECK "Check the scratch run's sharing" OFF)
set(BASIC_SCRATCH_JUNK 165 CACHE STRING "The scratch check's junk seed, 1 to 255")
if(BASIC_SCRATCH_CHECK)
    set(basic_scratch_check 1)
    set(basic_slow --slow 8
        --skip ${CMAKE_CURRENT_SOURCE_DIR}/tests/testzeropage.skip)
else()
    set(basic_scratch_check 0)
    set(basic_slow)
endif()
# Graphics are in both dialects: the VSYNC interrupt and the devices in
# XRAM (src/tick.s), and the screen (src/gfx.s). Each mode's drawing
# code (src/gset.s) is not in the dialect's image: the ROM carries it,
# for each dialect, as the assets dialect-<label>a to dialect-<label>l
# (modes 1 to 12), which SCREEN reads.

#
# basic_rom(<target> [<program>...]) adds the BASIC programs to the ROM as
# well, each a named asset by its file name, which RUN "ROM:<name>" loads,
# with ROM: put in front of the .BAS names it quotes (tools/romify.py).
# The dialects are built once, for the first target; a later target uses
# those images, so it is built after the first one.
function(basic_rom target)
    if(TARGET dialect-5)
        add_executable(${target} EXCLUDE_FROM_ALL)
        add_dependencies(${target} ${basic_rom_first})
        set(build_dialects OFF)
    else()
        add_executable(${target})
        set(basic_rom_first ${target} PARENT_SCOPE)
        set(build_dialects ON)
    endif()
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
        set(image ${out}/dialect-${label}.bin)
        rp6502_asset(${target} dialect-${label} ${image})
        if(NOT build_dialects)
            continue()
        endif()
        add_library(${lib} OBJECT src/msbasic.s)
        target_compile_options(${lib} PRIVATE
            "SHELL:--asm-define DIALECT=${label}"
            "SHELL:--asm-define CACHE_FRAMES=${BASIC_CACHE_FRAMES}"
            "SHELL:--asm-define PAGER_TEST=${basic_pager_test}"
            "SHELL:--asm-define SCRATCH_CHECK=${basic_scratch_check}"
            "SHELL:--asm-define SCRATCH_JUNK=${BASIC_SCRATCH_JUNK}"
            "SHELL:--asm-include-dir ${CMAKE_CURRENT_BINARY_DIR}"
        )
        add_dependencies(${lib} basic_version)
        set(modes)
        foreach(letter a b c d e f g h i j k l z y)
            list(APPEND modes ${image}.${letter})
        endforeach()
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
    endforeach()
    # Each dialect's drawing code, a mode at a time (src/gfx.s SCREEN),
    # after the dialects, which the RIA finds first.
    foreach(label 5 4)
        foreach(letter a b c d e f g h i j k l)
            rp6502_asset(${target} dialect-${label}${letter}
                ${out}/dialect-${label}.bin.${letter})
        endforeach()
    endforeach()
    # The sound: each dialect's sound code (src/snd.s), and the standard
    # instruments, one asset for both (src/gm.s), which the loader reads
    # straight into XRAM. Read by the first PLAY, SFX or INSTRUMENT.
    foreach(label 5 4)
        rp6502_asset(${target} dialect-${label}z ${out}/dialect-${label}.bin.z)
    endforeach()
    # BASIC's tables in XRAM: each dialect's messages, error words and
    # maths' series and constants (src/dialect.cfg XRY), then its
    # overlays' code (src/overlay.s), which INIT reads straight into
    # XRAM at every start.
    foreach(label 5 4)
        rp6502_asset(${target} dialect-${label}y ${out}/dialect-${label}.bin.y)
    endforeach()
    set(gm ${out}/dialect-gm.bin)
    if(build_dialects)
        add_library(dialect-gm-obj OBJECT src/gm.s)
        add_custom_command(
            OUTPUT ${gm}
            COMMAND ${CMAKE_LINKER} -C ${CMAKE_CURRENT_SOURCE_DIR}/src/gm.cfg
                -o ${gm} $<TARGET_OBJECTS:dialect-gm-obj>
            DEPENDS dialect-gm-obj $<TARGET_OBJECTS:dialect-gm-obj> src/gm.cfg
            COMMAND_EXPAND_LISTS
            VERBATIM
        )
    endif()
    rp6502_asset(${target} dialect-gm ${gm})
    rp6502_asset(${target} help src/help.txt)
    # Each program goes in with ROM: put in front of the .BAS names it
    # quotes (tools/romify.py), so its CHAIN and RUN find the others there.
    foreach(program IN LISTS ARGN)
        get_filename_component(name ${program} NAME)
        set(rom_program ${out}/${target}-rom/${name})
        add_custom_command(
            OUTPUT ${rom_program}
            COMMAND ${CMAKE_COMMAND} -E make_directory ${out}/${target}-rom
            COMMAND ${Python3_EXECUTABLE}
                ${CMAKE_CURRENT_SOURCE_DIR}/tools/romify.py
                ${program} ${rom_program}
            DEPENDS ${program} tools/romify.py
            VERBATIM
        )
        rp6502_asset(${target} ${name} ${rom_program})
    endforeach()
    rp6502_byproduct(${target} RAM(0x0200) ${target}.0200)
    rp6502_byproduct(${target} RAM(0xFC80) ${target}.FC80)
    rp6502_executable(${target} RESET 0x0200)
endfunction()

basic_rom(basic)

# samples.rp6502: BASIC with the programs in samples/ in the ROM, which
# RUN "ROM:SAMPLES.BAS" starts. Not built by default:
# cmake --build build/cc65/release --target samples
file(GLOB basic_samples CONFIGURE_DEPENDS samples/*.BAS)
basic_rom(samples ${basic_samples})

# Tests: each tests/cases/**/name.bas (typed input) with name.out (what
# BASIC prints) is one test, run by tests/basic.py, and so is each case
# of the screen's, tests/g. Each tests/scripts/**/name.txt and
# tests/gscripts/name.txt is an emulator script, for what typed lines
# can't do, such as Ctrl-C. Run them with ctest, or all at once with
# tests/basic.py. The pager test build runs tests/pager alone: PGT's
# token moves the tokens after it.
if(BASIC_PAGER_TEST)
    file(GLOB_RECURSE basic_cases CONFIGURE_DEPENDS tests/pager/*.bas)
    set(basic_scripts)
else()
    file(GLOB_RECURSE basic_cases CONFIGURE_DEPENDS tests/cases/*.bas tests/g/*.bas)
    file(GLOB_RECURSE basic_scripts CONFIGURE_DEPENDS tests/scripts/*.txt tests/gscripts/*.txt)
endif()
if(BASIC_SCRATCH_CHECK)
    list(FILTER basic_scripts EXCLUDE REGEX "/gscripts/break-events\\.txt$")
endif()
# A case marked "#! mode" puts BASIC in a graphics mode, whose code
# SCREEN takes from the page cache (src/gfx.s): 28 frames, every mode's
# in both dialects, as the link prints them (tools/link_dialect.py;
# src/msbasic.s GS_RUN_A), and the link keeps the cache 8 at least past
# them. A build whose cache is capped below those 36
# (BASIC_CACHE_FRAMES, as cc65/TestLowCache) leaves those cases out.
set(basic_no_modes OFF)
if(BASIC_CACHE_FRAMES GREATER 0 AND BASIC_CACHE_FRAMES LESS 36)
    set(basic_no_modes ON)
endif()
# basic.<name> runs in dialect 4, basic5.<name> in dialect 5; a case that
# picks its own dialect (#! args -d<label>) runs once. A case's name is
# its path under tests/cases (tests/pager in the pager test build), or
# under tests for the rest: g.<name>.
foreach(case IN LISTS basic_cases)
    if(case MATCHES "/tests/(cases|pager)/")
        file(RELATIVE_PATH name ${CMAKE_CURRENT_SOURCE_DIR}/tests/${CMAKE_MATCH_1} ${case})
    else()
        file(RELATIVE_PATH name ${CMAKE_CURRENT_SOURCE_DIR}/tests ${case})
    endif()
    if(basic_no_modes)
        file(STRINGS ${case} mode REGEX "^#! mode$")
        if(mode)
            continue()
        endif()
    endif()
    string(REGEX REPLACE "\\.bas$" "" name ${name})
    string(REPLACE "/" "." name ${name})
    rp6502_test(NAME basic.${name} COMMAND tests/basic.py ${basic_slow} --case ${case}
        $<TARGET_PROPERTY:basic,RP6502_ROM>)
    file(STRINGS ${case} own REGEX "^#! (args .*-[dD]|default)")
    if(NOT own)
        rp6502_test(NAME basic5.${name} COMMAND tests/basic.py ${basic_slow} --dialect 5 --case ${case}
            $<TARGET_PROPERTY:basic,RP6502_ROM>)
    endif()
endforeach()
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

# rp6asm: the assembler, tools/rp6asm.py.
rp6502_test(NAME rp6asm COMMAND tests/rp6asm/test_rp6asm.py)

# float.<routine>.<size>: fp.s's routines, called in the built dialect 4 by a
# 65C02 emulator of the test's own and checked against quad precision
# (tests/float/ftest.cc). It is a program for this computer: without a g++
# that has libquadmath these tests are left out.
find_program(BASIC_HOST_CXX NAMES g++)
if(BASIC_HOST_CXX AND NOT BASIC_PAGER_TEST AND NOT BASIC_SCRATCH_CHECK)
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
                list(APPEND ftests float.${routine}.${size})
            endforeach()
        endforeach()
        add_test(NAME float.convert
            COMMAND ${ftest} ${CMAKE_CURRENT_BINARY_DIR}/dialect-4 convert double)
        # They read the image and its symbols (dialect-4.bin, .bin.y, .dbg)
        # straight from the build: after the build's own test, which may
        # link them again, never while it does.
        set_tests_properties(${ftests} float.convert PROPERTIES
            FIXTURES_REQUIRED rp6502.build)
    else()
        message(STATUS "No libquadmath: the float tests are left out")
    endif()
endif()
