cmake_minimum_required(VERSION 3.28)

include(${CMAKE_CURRENT_LIST_DIR}/tools/rp6502.cmake)

project(MSBASIC-RP6502 RP6ASM)

# The version in BASIC's banner. A developer's build shows the time instead.
set(BASIC_VERSION "" CACHE STRING "The version in the banner")

# The tables of the maths, made by a script.
find_package(Python3 REQUIRED COMPONENTS Interpreter)
set(fpconst ${CMAKE_CURRENT_BINARY_DIR}/fpconst.asm)
add_custom_command(OUTPUT ${fpconst}
    COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/src/fpconst.py ${fpconst}
    DEPENDS src/fpconst.py
    VERBATIM)
set_source_files_properties(src/msbasic.asm PROPERTIES OBJECT_DEPENDS ${fpconst})

# A ROM of BASIC: the program that starts it, and both dialects. After the
# target come settings for a test version (src/defines.asm lists them).
function(basic_rom target)
    target_include_directories(${target} PRIVATE ${CMAKE_CURRENT_BINARY_DIR})
    target_compile_definitions(${target} PRIVATE ${ARGN})
    if(BASIC_VERSION)
        target_compile_definitions(${target} PRIVATE "BASIC_VERSION=\"${BASIC_VERSION}\"")
    endif()
    rp6502_asm(${target} src/boot.asm)
    rp6502_asm(${target} src/msbasic.asm DIALECT=5)
    rp6502_asm(${target} src/msbasic.asm DIALECT=4)
    rp6502_asset(${target} help src/help.txt)
    rp6502_executable(${target})
endfunction()

add_executable(basic)
basic_rom(basic)

# BASIC with the sample programs in the ROM. To build it:
# cmake --build build/rp6asm/release --target samples
# The programs find each other in the ROM, so their file names get ROM: added.
add_executable(samples EXCLUDE_FROM_ALL)
add_dependencies(samples basic)
file(GLOB samples CONFIGURE_DEPENDS samples/*.BAS)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ${samples})
foreach(sample IN LISTS samples)
    get_filename_component(name ${sample} NAME)
    file(READ ${sample} text)
    string(REGEX REPLACE "\"([^\":]+\\.[Bb][Aa][Ss])\"" "\"ROM:\\1\"" text "${text}")
    file(WRITE ${CMAKE_CURRENT_BINARY_DIR}/samples-rom/${name} "${text}")
    rp6502_asset(samples ${name} ${CMAKE_CURRENT_BINARY_DIR}/samples-rom/${name})
endforeach()
get_target_property(rom basic RP6502_ROM)
rp6502_executable(samples ${rom})

include(tests/tests.cmake)
