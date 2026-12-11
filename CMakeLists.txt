cmake_minimum_required(VERSION 3.28)

include(${CMAKE_CURRENT_LIST_DIR}/tools/rp6502.cmake)

project(MSBASIC-RP6502 ASM)

add_executable(basic)
target_link_options(basic PRIVATE
    -C ${CMAKE_CURRENT_SOURCE_DIR}/src/msbasic.cfg
)
set_target_properties(basic PROPERTIES
    LINK_DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/src/msbasic.cfg
)
target_sources(basic PRIVATE
    src/msbasic.s
)
rp6502_asset(basic help src/help.txt)
rp6502_byproduct(basic RAM(0x00E8) basic.00E8)
rp6502_byproduct(basic RAM(0x1000) basic.1000)
rp6502_byproduct(basic RAM(0xC000) basic.C000)
rp6502_executable(basic RESET 0x1000)
# Tests: each tests/cases/**/name.bas (typed input) with name.out (what
# BASIC prints) is one test, run by tests/basic.py. Each tests/scripts/**/
# name.txt is an emulator script, for what typed lines can't do, such as
# Ctrl-C. Run them with ctest, or all at once with tests/basic.py.
file(GLOB_RECURSE basic_cases CONFIGURE_DEPENDS tests/cases/*.bas)
foreach(case IN LISTS basic_cases)
    file(RELATIVE_PATH name ${CMAKE_CURRENT_SOURCE_DIR}/tests/cases ${case})
    string(REGEX REPLACE "\\.bas$" "" name ${name})
    string(REPLACE "/" "." name ${name})
    rp6502_test(NAME basic.${name} COMMAND tests/basic.py --case ${case}
        $<TARGET_PROPERTY:basic,RP6502_ROM>)
endforeach()
file(GLOB_RECURSE basic_scripts CONFIGURE_DEPENDS tests/scripts/*.txt)
foreach(script IN LISTS basic_scripts)
    file(RELATIVE_PATH name ${CMAKE_CURRENT_SOURCE_DIR}/tests/scripts ${script})
    string(REGEX REPLACE "\\.txt$" "" name ${name})
    string(REPLACE "/" "." name ${name})
    rp6502_test(NAME script.${name} COMMAND ${script}
        $<TARGET_PROPERTY:basic,RP6502_ROM>)
endforeach()

rp6502_web(basic CONFIG [[
    title: 'Microsoft BASIC',
    db: 'msbasic',
    footer: true,
]])
