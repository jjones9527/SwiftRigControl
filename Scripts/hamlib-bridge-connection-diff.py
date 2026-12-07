#!/usr/bin/env python3
"""Connection-level rigctld behaviour: Hamlib rigctld vs SwiftRigControl's server.

hamlib-bridge-diff.py compares the *shape of one reply* per command. This
script compares how the two servers treat the byte stream itself: lines
split across packets, several commands in one packet, CRLF, blank lines,
quit commands, unknown commands, oversized lines, a missing final newline
and binary junk. For each scenario it records what came back and whether
the server closed the connection.

Both servers drive a dummy rig (`rigctld -m 1` and `RigctldEmulator -r DUMMY`),
so values differ and are masked as in hamlib-bridge-diff.py; a MATCH means
"treats the stream the same way", not "same radio state".

    HAMLIB_BUILD=$HOME/Developer/hamlib-build Scripts/hamlib-bridge-connection-diff.py \\
        --json /tmp/bridge-connection.json --markdown /tmp/bridge-connection.md

Build the emulator first:
    (cd Tools/SwiftRigControlTools && swift build --product RigctldEmulator)
"""
import argparse
import json
import os
import re
import socket
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EMULATOR = ROOT / "Tools/SwiftRigControlTools/.build/debug/RigctldEmulator"
NUMBER = re.compile(r"-?\d+(\.\d+)?")

# name, list of (bytes, pause-after-seconds) sends, half-close the write side at the end
SCENARIOS = [
    ("single command", [(b"f\n", 0)], False),
    ("two commands, one packet", [(b"f\nm\n", 0)], False),
    ("three commands, one packet", [(b"f\nt\nf\n", 0)], False),
    ("command split mid-line", [(b"f", 0.3), (b"\n", 0)], False),
    ("long name split mid-word", [(b"\\get_", 0.3), (b"freq\n", 0)], False),
    ("CRLF line ending", [(b"f\r\n", 0)], False),
    ("CRLF on two commands", [(b"f\r\nt\r\n", 0)], False),
    ("blank line then command", [(b"\nf\n", 0)], False),
    ("only a blank line", [(b"\n", 0)], False),
    ("leading space", [(b" f\n", 0)], False),
    ("trailing space", [(b"f \n", 0)], False),
    ("tab before argument", [(b"F\t14074000\n", 0)], False),
    ("quit lower case", [(b"q\n", 0)], False),
    ("quit upper case", [(b"Q\n", 0)], False),
    ("command then quit", [(b"f\nq\n", 0)], False),
    ("command after quit", [(b"q\nf\n", 0)], False),
    ("unknown command", [(b"zzz\n", 0)], False),
    ("unknown long name", [(b"\\nosuchcommand\n", 0)], False),
    ("unknown then valid", [(b"zzz\nf\n", 0)], False),
    ("missing final newline then EOF", [(b"f", 0)], True),
    ("complete line then EOF", [(b"f\n", 0)], True),
    ("EOF with nothing sent", [], True),
    ("missing argument", [(b"F\n", 0)], False),
    ("non-numeric argument", [(b"F abc\n", 0)], False),
    ("overlong line (5000 bytes)", [(b"f " + b"x" * 5000 + b"\n", 0)], False),
    ("overlong line then valid command", [(b"f " + b"x" * 5000 + b"\nf\n", 0)], False),
    ("NUL byte in line", [(b"f\x00\n", 0)], False),
    ("high bytes in line", [(b"f\xff\xfe\n", 0)], False),
    ("telnet-style CR only", [(b"f\r", 0)], False),
    ("semicolon-separated pair", [(b"f;m\n", 0)], False),
]


# Differences kept on purpose. rigctld reads one command character at a time
# and ignores what it can't place; we read whole lines and always answer one.
INTENTIONAL = {
    "unknown command": "rigctld runs `zzz` as three single-letter `z` commands; we answer one RPRT -1 for the line",
    "unknown long name": "rigctld stays silent on an unknown `\\name`, which leaves a client waiting; we answer RPRT -1",
    "unknown then valid": "follows from the two rows above",
    "missing argument": "rigctld blocks reading the missing argument from the next line; we answer RPRT -1 at once",
    "overlong line (5000 bytes)": "rigctld runs each character as a command; we drop lines over 4096 bytes whole (Hamlib c0adbb2 bounds its reads)",
    "overlong line then valid command": "same: the oversized line is dropped, the next command is answered",
    "NUL byte in line": "we answer RPRT -1; rigctld answers `f` and ignores the NUL",
    "high bytes in line": "we answer RPRT -1 for the garbled line; rigctld ignores the junk and runs `f`",
    "telnet-style CR only": "rigctld ends a line at CR; we need LF (CRLF works). Accepting a bare CR would add an empty line to `H` bodies",
    "semicolon-separated pair": "`;` selects rigctld's extended-reply separator; the library has no one-line command separator",
}

MODE_WORDS = re.compile(r"\b(USB|LSB|CW|CWR|AM|FM|WFM|RTTY|RTTYR|PKTUSB|PKTLSB|PKTFM)\b")


def wait_port(port, deadline=8.0):
    end = time.time() + deadline
    while time.time() < end:
        try:
            with socket.create_connection(("127.0.0.1", port), timeout=0.2):
                return True
        except OSError:
            time.sleep(0.1)
    return False


def play(port, sends, half_close):
    """Run one scenario and return {reply, closed}."""
    try:
        s = socket.create_connection(("127.0.0.1", port), timeout=2)
    except OSError as error:
        return {"reply": "", "closed": None, "error": str(error)}
    with s:
        for data, pause in sends:
            s.sendall(data)
            if pause:
                time.sleep(pause)
        if half_close:
            s.shutdown(socket.SHUT_WR)
        s.settimeout(0.8)
        data, closed = b"", False
        while True:
            try:
                chunk = s.recv(65536)
            except socket.timeout:
                break
            except ConnectionError:
                closed = True
                break
            if not chunk:
                closed = True
                break
            data += chunk
    return {"reply": data.decode("latin-1"), "closed": closed}


def shape(reply):
    """Mask numbers; keep line structure and RPRT codes."""
    lines = []
    for line in reply.replace("\r", "\\r").split("\n"):
        if line == "":
            continue
        lines.append(line if line.startswith("RPRT ") else MODE_WORDS.sub("<mode>", NUMBER.sub("<n>", line)))
    return lines


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--json")
    parser.add_argument("--markdown")
    args = parser.parse_args()

    build = Path(os.environ.get("HAMLIB_BUILD", Path.home() / "Developer/hamlib-build"))
    version = subprocess.run([str(build / "tests/rigctl"), "--version"],
                             capture_output=True, text=True, check=True).stdout.strip()
    hport, sport = 45350, 45351
    hamlib = subprocess.Popen([str(build / "tests/rigctld"), "-m", "1", "-t", str(hport)],
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    swift = subprocess.Popen([str(EMULATOR), "-p", str(sport), "-r", "DUMMY"],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    results = []
    try:
        if not (wait_port(hport) and wait_port(sport)):
            sys.exit("servers did not start")
        for name, sends, half_close in SCENARIOS:
            h, s = play(hport, sends, half_close), play(sport, sends, half_close)
            same = shape(h["reply"]) == shape(s["reply"]) and h["closed"] == s["closed"]
            verdict = "MATCH" if same else ("INTENTIONAL" if name in INTENTIONAL else "DIFF")
            results.append({"scenario": name, "verdict": verdict,
                            "hamlib": {**h, "shape": shape(h["reply"])},
                            "swift": {**s, "shape": shape(s["reply"])}})
            print(f"{verdict:11} {name:<36} hamlib={shape(h['reply'])} closed={h['closed']}"
                  + ("" if same else f"  swift={shape(s['reply'])} closed={s['closed']}"))
        # The servers must still be answering after all of that.
        alive = [bool(play(p, [(b"f\n", 0)], False)["reply"]) for p in (hport, sport)]
    finally:
        hamlib.terminate()
        swift.terminate()
    matches = sum(r["verdict"] == "MATCH" for r in results)
    intentional = sum(r["verdict"] == "INTENTIONAL" for r in results)
    print(f"\n{matches}/{len(results)} scenarios match, {intentional} differ on purpose, "
          f"{len(results) - matches - intentional} unexplained; servers alive afterwards: hamlib={alive[0]} swift={alive[1]}")
    if args.json:
        Path(args.json).write_text(json.dumps({"reference": version, "results": results,
                                               "alive_after": alive}, indent=1) + "\n")
    if args.markdown:
        lines = [f"# rigctld connection behaviour ({version})", "",
                 f"{matches}/{len(results)} scenarios match, {intentional} differ on purpose, "
                 f"{len(results) - matches - intentional} unexplained. Servers alive afterwards: Hamlib {alive[0]}, Swift {alive[1]}.", "",
                 "| Scenario | Verdict | Hamlib | Swift | Why |", "| --- | --- | --- | --- | --- |"]
        for r in results:
            def cell(side):
                return f"`{side['shape']}` closed={side['closed']}".replace("|", "\\|")
            lines.append(f"| {r['scenario']} | {r['verdict']} | {cell(r['hamlib'])} | {cell(r['swift'])} | "
                         f"{INTENTIONAL.get(r['scenario'], '')} |")
        Path(args.markdown).write_text("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()
