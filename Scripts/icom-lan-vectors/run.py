#!/usr/bin/env python3
"""Regenerate the reference vectors behind IcomLANPacketTests / IcomLANSequencingTests.

Compiles Hamlib's own Icom network packet and sequencing C code and runs the
small drivers beside this file, printing the bytes and traces the Swift tests
expect.

    Scripts/icom-lan-vectors/run.py [packets|responses|sequencing ...]

Needs a Hamlib source checkout (HAMLIB_SRC, default ~/Developer/hamlib) and a
configured build tree for hamlib/config.h (HAMLIB_BUILD, default
~/Developer/hamlib-build). Binaries go to a temp dir; nothing is installed.
Hamlib's network files are LGPL-2.1-or-later (c) 2026 Mikael Nousiainen OH3BHX.
"""
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.environ.get("HAMLIB_SRC", os.path.expanduser("~/Developer/hamlib"))
BUILD = os.environ.get("HAMLIB_BUILD", os.path.expanduser("~/Developer/hamlib-build"))
DRIVERS = {
    "packets": ("packets.c", "network_proto.c"),
    "responses": ("responses.c", "network_proto.c"),
    "sequencing": ("sequencing.c", "network_seqbuf.c"),
}
FLAGS = [f"-I{SRC}/rigs/icom", f"-I{SRC}/include", f"-I{BUILD}", f"-I{BUILD}/include", "-DHAVE_CONFIG_H"]


def main():
    revision = subprocess.run(["git", "-C", SRC, "rev-parse", "--short", "HEAD"],
                              capture_output=True, text=True, check=True).stdout.strip()
    print(f"Hamlib source revision: {revision}", file=sys.stderr)
    with tempfile.TemporaryDirectory() as out:
        for name in sys.argv[1:] or DRIVERS:
            driver, library = DRIVERS[name]
            binary = os.path.join(out, name)
            subprocess.run(["cc", *FLAGS, os.path.join(HERE, driver), f"{SRC}/rigs/icom/{library}", "-o", binary],
                           check=True)
            print(f"== {name}")
            subprocess.run([binary], check=True)


if __name__ == "__main__":
    main()
