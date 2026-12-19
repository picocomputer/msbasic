# Writes the version of this build to OUT as ca65 defines, BASIC_VERSION
# and BASIC_VERSION_UPPER, the way the rp6502 firmware stamps itself:
#   a release:          Version 1.2
#   a CI build:         CI <run id>
#   a developer build:  the time of the build, such as Dec 10 2026 23:41:07 PST
# Run with: cmake -DOUT=<file> [-DVERSION=<v>] [-DCI=<id>] -P version.cmake
# OUT is rewritten only when it changes.
if(VERSION)
    set(stamp "Version ${VERSION}")
elseif(CI)
    set(stamp "CI ${CI}")
else()
    string(TIMESTAMP stamp "%b %d %Y %H:%M:%S %Z")
endif()
string(TOUPPER "${stamp}" upper)
set(new ".define BASIC_VERSION \"${stamp}\"\n.define BASIC_VERSION_UPPER \"${upper}\"\n")
set(old "")
if(EXISTS "${OUT}")
    file(READ "${OUT}" old)
endif()
if(NOT new STREQUAL old)
    file(WRITE "${OUT}" "${new}")
endif()
