cmake_minimum_required(VERSION 3.28)

include(${CMAKE_CURRENT_LIST_DIR}/tools/rp6502.cmake)

project(MSBASIC-RP6502 RP6ASM)

# The ROM: the boot program and the loader (src/boot.asm), and both dialects,
# made of the same source. A dialect is only assets, which the loader reads:
# its image, dialect-<label>, its overlays and tables, and each mode's drawing
# code. The default dialect, 5, comes first, since the RIA searches the assets
# in order.
add_executable(basic)

# The version in the banner: a release passes -DBASIC_VERSION="Version 1.2" and
# a CI build its run. Without one it is the time of the build (src/defines.asm).
set(BASIC_VERSION "" CACHE STRING "What the banner says; the time of the build if empty")
if(BASIC_VERSION)
    target_compile_definitions(basic PRIVATE "BASIC_VERSION=\"${BASIC_VERSION}\"")
endif()

# Test builds, each with a preset (CMakePresets.json): rp6asm/TestPager,
# rp6asm/TestZeroPage and rp6asm/TestLowCache. BASIC_CACHE_FRAMES caps the RAM frames the pager uses (0:
# all the free RAM; else at least 4), to test paging under pressure
# (rp6asm/TestLowCache).
# BASIC_PAGER_TEST adds the statement PGT, which drives the pager
# (src/pgtest.asm; rp6asm/TestPager); such a build runs the cases in tests/pager, not the
# others (PGT's token moves the tokens after it).
set(BASIC_CACHE_FRAMES 0 CACHE STRING "Pager frames: 0 = all free RAM, else at least 4")
option(BASIC_PAGER_TEST "Add PGT and run tests/pager" OFF)
# BASIC_SCRATCH_CHECK adds the check of zero page's scratch run
# (src/ram.asm, src/scheck.asm; rp6asm/TestZeroPage): who holds each byte, a stop ("?Scratch",
# then an error) when two meet, and junk wherever the bytes are dead,
# seeded by BASIC_SCRATCH_JUNK (1 to 255; 0 puts none in, at the same
# speed). Such a build runs the cases slower: their time limits are
# multiplied (tests/basic.py --slow), and the few whose answers depend on
# BASIC's speed are left out (tests/testzeropage.skip, and the script
# gscripts/break-events, whose Ctrl-C then lands in the handler), as are
# the float tests, which call routines with no BASIC around them.
option(BASIC_SCRATCH_CHECK "Check the scratch run's sharing" OFF)
set(BASIC_SCRATCH_JUNK 165 CACHE STRING "The scratch check's junk seed, 1 to 255")
target_compile_definitions(basic PRIVATE
    CACHE_FRAMES=${BASIC_CACHE_FRAMES}
    PAGER_TEST=$<BOOL:${BASIC_PAGER_TEST}>
    SCRATCH_CHECK=$<BOOL:${BASIC_SCRATCH_CHECK}>
    SCRATCH_JUNK=${BASIC_SCRATCH_JUNK}
)
set(basic_slow)
if(BASIC_SCRATCH_CHECK)
    set(basic_slow --slow 8
        --skip ${CMAKE_CURRENT_SOURCE_DIR}/tests/testzeropage.skip)
endif()

# The maths' series and constants.
find_package(Python3 REQUIRED COMPONENTS Interpreter)
set(fpconst ${CMAKE_CURRENT_BINARY_DIR}/fpconst.asm)
add_custom_command(OUTPUT ${fpconst}
    COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/src/fpconst.py ${fpconst}
    DEPENDS src/fpconst.py
    VERBATIM)
set_source_files_properties(src/msbasic.asm PROPERTIES OBJECT_DEPENDS ${fpconst})
target_include_directories(basic PRIVATE ${CMAKE_CURRENT_BINARY_DIR})

rp6502_asm(basic src/boot.asm)
rp6502_asm(basic src/msbasic.asm DIALECT=5)
rp6502_asm(basic src/msbasic.asm DIALECT=4)
rp6502_asset(basic help src/help.txt)
rp6502_executable(basic)

# samples.rp6502: BASIC with the programs in samples/ in the ROM, which
# RUN "ROM:SAMPLES.BAS" starts. Not built by default:
# cmake --build build/rp6asm/release --target samples
# The .BAS names that a program quotes get ROM: in front, so its CHAIN and RUN
# find the others in the ROM.
add_executable(samples EXCLUDE_FROM_ALL)
add_dependencies(samples basic)
file(GLOB basic_samples CONFIGURE_DEPENDS samples/*.BAS)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ${basic_samples})
foreach(program IN LISTS basic_samples)
    get_filename_component(name ${program} NAME)
    set(rom_program ${CMAKE_CURRENT_BINARY_DIR}/samples-rom/${name})
    file(READ ${program} text)
    string(REGEX REPLACE "\"([^\":]+\\.[Bb][Aa][Ss])\"" "\"ROM:\\1\"" text "${text}")
    file(WRITE ${rom_program} "${text}")
    rp6502_asset(samples ${name} ${rom_program})
endforeach()
get_target_property(basic_rom basic RP6502_ROM)
rp6502_executable(samples ${basic_rom})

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
# SCREEN takes from the page cache (src/gfx.asm): 28 frames, every mode's
# in both dialects (src/msbasic.asm MODE_FRAMES), and the cache keeps 8 at
# least past them. A build whose cache is capped below those 36
# (BASIC_CACHE_FRAMES, as rp6asm/TestLowCache) leaves those cases out.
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

# float.<routine>.<size>: fp.asm's routines, called in the built dialect 4 by a
# 65C02 emulator of the test's own and checked against quad precision
# (tests/float/ftest.cc). It is a program for this computer: without a g++
# that has libquadmath these tests are left out.
find_program(BASIC_HOST_CXX NAMES g++)
if(BASIC_HOST_CXX AND NOT BASIC_PAGER_TEST AND NOT BASIC_SCRATCH_CHECK)
    set(dialect_4 ${CMAKE_CURRENT_BINARY_DIR}/basic/asm/msbasic-DIALECT-4)
    set(ftest_src ${CMAKE_CURRENT_SOURCE_DIR}/tests/float/ftest.cc)
    execute_process(COMMAND ${BASIC_HOST_CXX} -std=gnu++17 -x c++ - -lquadmath
        -o ${CMAKE_CURRENT_BINARY_DIR}/ftest_try
        INPUT_FILE ${CMAKE_CURRENT_SOURCE_DIR}/tests/float/try.cc
        RESULT_VARIABLE ftest_no OUTPUT_QUIET ERROR_QUIET)
    if(ftest_no EQUAL 0)
        set(ftest ${CMAKE_CURRENT_BINARY_DIR}/ftest)
        add_custom_command(OUTPUT ${ftest}
            COMMAND ${BASIC_HOST_CXX} -O2 -std=gnu++17 -w ${ftest_src} -lquadmath -o ${ftest}
            DEPENDS ${ftest_src} tests/float/emu.h tests/float/fp.h
            VERBATIM)
        add_custom_target(ftest_program ALL DEPENDS ${ftest})
        foreach(routine add sub mul div sqr sin cos tan atn log exp pow int cmp toint fromint pack read digits list)
            foreach(size single double)
                add_test(NAME float.${routine}.${size}
                    COMMAND ${ftest} ${dialect_4} ${routine} ${size})
                list(APPEND ftests float.${routine}.${size})
            endforeach()
        endforeach()
        add_test(NAME float.convert
            COMMAND ${ftest} ${dialect_4} convert double)
        # They read the dialect and its symbols (.rp6502, .sym) straight from
        # the build: after the build's own test, which may make them again,
        # never while it does.
        set_tests_properties(${ftests} float.convert PROPERTIES
            FIXTURES_REQUIRED rp6502.build)
    else()
        message(STATUS "No libquadmath: the float tests are left out")
    endif()
endif()
