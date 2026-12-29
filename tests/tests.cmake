# The tests. Run them all with: ctest --test-dir build/rp6asm/release -j 8

# BASIC, a folder of cases at a time, in both dialects (tests/basic.py).
file(GLOB folders LIST_DIRECTORIES true RELATIVE ${CMAKE_CURRENT_SOURCE_DIR}/tests
    CONFIGURE_DEPENDS
    ${CMAKE_CURRENT_SOURCE_DIR}/tests/cases/*)
foreach(folder IN LISTS folders ITEMS g)
    get_filename_component(name ${folder} NAME)
    rp6502_test(NAME basic.${name} TARGET basic COMMAND tests/basic.py
        -j 4 --rom $<TARGET_PROPERTY:basic,RP6502_ROM> ${CMAKE_CURRENT_SOURCE_DIR}/tests/${folder})
    set_tests_properties(basic.${name} PROPERTIES PROCESSORS 4)
endforeach()

# What needs more than typing, such as Ctrl-C: scripts for the emulator.
file(GLOB_RECURSE scripts CONFIGURE_DEPENDS
    RELATIVE ${CMAKE_CURRENT_SOURCE_DIR}/tests/scripts tests/scripts/*.txt)
foreach(script IN LISTS scripts)
    string(REGEX REPLACE "\\.txt$" "" name ${script})
    string(REPLACE "/" "." name ${name})
    rp6502_test(NAME script.${name} TARGET basic COMMAND tests/scripts/${script}
        $<TARGET_PROPERTY:basic,RP6502_ROM>)
endforeach()

# The maths, one routine at a time.
foreach(routine add sub mul div sqr sin cos tan atn log exp pow int cmp toint fromint pack convert read digits list)
    rp6502_test(NAME float.${routine} TARGET basic COMMAND tests/float.py
        $<TARGET_PROPERTY:basic,RP6502_ROM> ${routine})
endforeach()

# The assembler.
rp6502_test(NAME rp6asm COMMAND tests/rp6asm/test_rp6asm.py)

# Test versions of BASIC, which are built only when their tests run. Each
# runs a short list of cases. To run every case, after a risky change:
# cmake --build build/rp6asm/release --target zeropage-all
# cmake --build build/rp6asm/release --target lowcache-all
function(basic_test_version name settings)
    add_executable(basic-${name} EXCLUDE_FROM_ALL)
    basic_rom(basic-${name} ${settings})
    set(run tests/basic.py -j 4 --rom $<TARGET_PROPERTY:basic-${name},RP6502_ROM>)
    rp6502_test(NAME ${name} TARGET basic-${name} COMMAND ${run} ${ARGN})
    set_tests_properties(${name} PROPERTIES PROCESSORS 4)
endfunction()

# Stops when two jobs use a byte of zero page at once (src/scheck.asm).
set(slow --slow 8 --skip ${CMAKE_CURRENT_SOURCE_DIR}/tests/zeropage.skip)
basic_test_version(zeropage SCRATCH_CHECK=1
    ${slow} --list ${CMAKE_CURRENT_SOURCE_DIR}/tests/zeropage.list)
# Little memory for pages, so BASIC swaps them all the time. No graphics mode fits.
basic_test_version(lowcache CACHE_FRAMES=7
    --list ${CMAKE_CURRENT_SOURCE_DIR}/tests/lowcache.list)
# With the statement PGT, which drives the pager (src/pgtest.asm).
basic_test_version(pager PAGER_TEST=1 ${CMAKE_CURRENT_SOURCE_DIR}/tests/pager)

add_custom_target(zeropage-all USES_TERMINAL VERBATIM DEPENDS basic-zeropage
    COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/tests/basic.py ${slow}
        --rom $<TARGET_PROPERTY:basic-zeropage,RP6502_ROM>)
add_custom_target(lowcache-all USES_TERMINAL VERBATIM DEPENDS basic-lowcache
    COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/tests/basic.py --no-modes
        --rom $<TARGET_PROPERTY:basic-lowcache,RP6502_ROM>)
