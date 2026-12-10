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
rp6502_web(basic CONFIG [[
    title: 'Microsoft BASIC',
    db: 'msbasic',
    footer: 'SAVE "name" keeps a program in this browser. Type a line number then TAB to edit that line.',
]])
