#!/usr/bin/env python3
"""Copies a BASIC program for the ROM: every quoted file name ending in
.BAS that names no drive ("SAMPLES.BAS") gets ROM: in front of it
("ROM:SAMPLES.BAS"), so a program's CHAIN and RUN find the others among
the ROM's assets. The files in samples/ name no drive, so they also run
from a drive as they are.

  romify.py IN OUT
"""

import re
import sys

NAME = re.compile(r'"([^":]+\.BAS)"', re.IGNORECASE)

with open(sys.argv[1], "rb") as f:
    text = f.read().decode("latin-1")
with open(sys.argv[2], "wb") as f:
    f.write(NAME.sub(r'"ROM:\1"', text).encode("latin-1"))
