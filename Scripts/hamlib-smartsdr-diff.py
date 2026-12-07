#!/usr/bin/env python3
"""Differential audit for the FlexRadio SmartSDR TCP slices (A-H).

The serial harnesses (hamlib-diff-audit.py and friends) cannot reach the
SmartSDR slices because SmartSDR is a TCP API on port 4992. This harness
replaces the radio with a small fake SmartSDR server and measures both
implementations against it:

  1. Hamlib: `rigctl -m <23005+slice> -r 127.0.0.1:<port> <command>`
     (each command in its own rigctl session, as hamlib-diff-audit.py does).
  2. SwiftRigControl: Tools/SwiftRigControlTools HamlibDiffClient with
     `--tcp 127.0.0.1:<port>`, running the same rigctl command strings
     through RigctldCommandHandler.

The server logs every `C<seq>|<command>` line it receives, tagged with the
command being run. Hamlib's first command in a session is the `sub slice`
issued by rig_open, so it is dropped; the sequence number is stripped so the
two sides compare on the command text. Each side gets its own server with
the same starting state (14.074 MHz USB, not transmitting).

The server is a simulator: it answers with the S/R framing from the
SmartSDR TCP/IP API documentation and the sample capture in Hamlib's
`smartsdr.c`, enforces the radio's real `mode_list`, and replays state
changes as `S` status lines. A MATCH means "sends the same commands and
parses the same replies the same way", not "works on a Flex radio".

Usage:

    (cd Tools/SwiftRigControlTools && swift build --product HamlibDiffClient)
    Scripts/hamlib-smartsdr-diff.py                       # slices A-H
    Scripts/hamlib-smartsdr-diff.py --slice A --json out.json --markdown out.md
"""

import argparse
import importlib.util
import json
import os
import socketserver
import subprocess
import sys
import threading
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
_spec = importlib.util.spec_from_file_location("audit", os.path.join(ROOT, "Scripts", "hamlib-diff-audit.py"))
audit = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(audit)

MODE_LIST = "LSB,USB,AM,CW,DIGL,DIGU,SAM,FM,NFM,DFM,RTTY"
# Commands both sides run, in order. State carries across them (one server
# per side), so the gets read back what the sets wrote.
COMMANDS = [
    "f", "F 7074000", "f", "F 14074000", "m",
    "M USB 0", "m", "M CW 0", "m", "M PKTUSB 0", "m", "M PKTLSB 0", "m",
    "M AM 0", "M FM 0", "M FMN 0", "m", "M LSB 0", "M RTTY 0", "M PKTFM 0",
    "t", "T 1", "t", "T 0", "t",
    "b CQ", "M CW 0", "b CQ", "\\stop_morse",
]


class FakeSmartSDR:
    """A one-slice SmartSDR TCP server that logs the commands it receives."""

    def __init__(self, slice_index):
        self.slice = slice_index
        self.freq_mhz = 14.074
        self.mode = "USB"
        self.tx_slice = 0
        self.transmitting = False
        self.label = "idle"
        self.log = []          # (label, connection index, command text)
        self.connections = 0
        self.lock = threading.Lock()
        outer = self

        class Handler(socketserver.StreamRequestHandler):
            def handle(self):
                try:
                    outer.serve(self)
                except ConnectionError:
                    pass  # rigctl closes the socket without a goodbye

        self.server = socketserver.ThreadingTCPServer(("127.0.0.1", 0), Handler)
        self.server.daemon_threads = True
        self.port = self.server.server_address[1]
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def stop(self):
        self.server.shutdown()
        self.server.server_close()

    def slice_status(self):
        return (f"S1A2B3C4D|slice {self.slice} in_use=1 sample_rate=24000 "
                f"RF_frequency={self.freq_mhz:.6f} index_letter={'ABCDEFGH'[self.slice]} "
                f"mode={self.mode} filter_lo=0 filter_hi=2800 tx={self.tx_slice} active=1 "
                f"mode_list={MODE_LIST}\n")

    def interlock_status(self):
        state = "TRANSMITTING" if self.transmitting else "READY"
        return f"S1A2B3C4D|interlock state={state}\n"

    def serve(self, handler):
        with self.lock:
            self.connections += 1
            connection = self.connections
        handler.wfile.write(b"V1.4.0.0\nH1A2B3C4D\n")
        handler.wfile.flush()
        while True:
            raw = handler.rfile.readline()
            if not raw:
                return
            line = raw.decode("ascii", "replace").rstrip("\r\n")
            if not line.startswith("C") or "|" not in line:
                continue
            head, command = line[1:].split("|", 1)
            with self.lock:
                self.log.append((self.label, connection, command))
                out = self.respond(head, command)
            handler.wfile.write(out.encode())
            handler.wfile.flush()

    def respond(self, seq, command):
        words = command.split()
        out, code = "", "0"
        if command.startswith("sub slice"):
            out = self.slice_status()
            if self.transmitting:
                out += self.interlock_status()
        elif command.startswith("slice tune") and len(words) >= 4:
            self.freq_mhz = float(words[3])
            out = self.slice_status()
        elif command.startswith("slice set") and len(words) >= 4:
            key, _, value = words[3].partition("=")
            if key == "mode":
                if value in MODE_LIST.split(","):
                    self.mode = value
                else:
                    code = "50000016"  # SmartSDR rejects a mode outside mode_list
            elif key == "tx":
                self.tx_slice = int(value)
            out = self.slice_status() if code == "0" else ""
        elif command.startswith("xmit") and len(words) == 2:
            self.transmitting = words[1] == "1"
            out = self.interlock_status()
        return out + f"R{seq}|{code}|\n"


def run_hamlib(model, server, command):
    # rigctl's command-line mode takes long names bare (`stop_morse`); the
    # leading backslash is interactive-mode syntax and is "not found" here.
    command = command.lstrip("\\")
    cmd = [audit.RIGCTL, "-m", str(model), "-r", f"127.0.0.1:{server.port}",
           "--set-conf=timeout=1500,retry=1", *command.split()]
    try:
        done = subprocess.run(cmd, capture_output=True, text=True, errors="replace",
                              timeout=60, stdin=subprocess.DEVNULL)
        stdout = done.stdout
    except subprocess.TimeoutExpired:
        return {"values": [], "error": "TIMEOUT"}
    values, error = [], None
    for line in stdout.splitlines():
        line = line.strip()
        if not line or line.startswith("Opened rig model"):
            continue
        if "error = " in line:
            error = line
            break
        values.append(line)
    return {"values": values, "error": error}


class SwiftSide:
    def __init__(self, name, server):
        self.proc = subprocess.Popen(
            [audit.CLIENT, "--radio", name, "--tcp", f"127.0.0.1:{server.port}"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, bufsize=1)
        first = self.proc.stdout.readline().strip()
        if first != "READY":
            raise RuntimeError(f"client failed to connect: {first}")

    def run(self, command):
        self.proc.stdin.write(command + "\n")
        self.proc.stdin.flush()
        lines = []
        while True:
            line = self.proc.stdout.readline()
            if not line:
                return {"values": [], "error": "CLIENT-CRASH"}
            if line.strip() == "@@END":
                break
            lines.append(line.strip())
        rprt = next((l for l in lines if l.startswith("RPRT")), "RPRT 0")
        return {"values": [l for l in lines if not l.startswith("RPRT")],
                "error": None if int(rprt.split()[1]) == 0 else rprt}

    def stop(self):
        try:
            self.proc.stdin.close()
            self.proc.wait(5)
        except Exception:
            self.proc.kill()


def commands_for(server, label, skip_open):
    seen = {}
    out = []
    for entry_label, connection, command in server.log:
        if entry_label != label:
            continue
        if skip_open and connection not in seen:
            seen[connection] = True
            if command.startswith("sub slice"):
                continue
        out.append(command.replace("  ", " "))
    return out


def audit_slice(letter):
    index = "ABCDEFGH".index(letter)
    name = f"FlexRadio SmartSDR Slice {letter}"
    model = 23005 + index
    hamlib_server, swift_server = FakeSmartSDR(index), FakeSmartSDR(index)
    swift = SwiftSide(name, swift_server)
    rows = []
    try:
        for number, command in enumerate(COMMANDS):
            # Unique per step: the same command repeats and must not share a log slot.
            label = f"{number}:{command}"
            hamlib_server.label = swift_server.label = label
            ham = run_hamlib(model, hamlib_server, command)
            ours = swift.run(command)
            time.sleep(0.1)
            ham["wire"] = commands_for(hamlib_server, label, skip_open=True)
            ours["wire"] = commands_for(swift_server, label, skip_open=False)
            same_wire = ham["wire"] == ours["wire"]
            # Swift re-sends `sub slice N` on every read; Hamlib subscribes once at
            # open and only drains pushed status lines (smartsdr.c:287 get_freq
            # comment: a repeated subscribe "causes audio problems"). Reported as
            # its own class so it does not hide other wire differences.
            resub_only = (not same_wire
                          and [c for c in ours["wire"] if not c.startswith("sub slice")] == ham["wire"])
            same_values = ham["values"] == ours["values"] and bool(ham["error"]) == bool(ours["error"])
            rows.append({"command": command, "hamlib": ham, "swift": ours,
                         "wire": "MATCH" if same_wire else "RESUB" if resub_only else "DIFFER",
                         "values": "MATCH" if same_values else "DIFFER"})
    finally:
        swift.stop()
        hamlib_server.stop()
        swift_server.stop()
    return {"radio": name, "model": model, "rows": rows}


def markdown(reports, sha):
    lines = [f"# SmartSDR TCP differential (Hamlib `{sha}`)", "",
             "Fake SmartSDR server; measures the commands each side sends and how each parses the replies.", ""]
    for report in reports:
        wire = sum(r["wire"] == "MATCH" for r in report["rows"])
        resub = sum(r["wire"] == "RESUB" for r in report["rows"])
        values = sum(r["values"] == "MATCH" for r in report["rows"])
        total = len(report["rows"])
        lines.append(f"## {report['radio']} (Hamlib model {report['model']}): wire {wire}/{total} "
                     f"(+{resub} differ only by a per-read `sub slice`), values {values}/{total}")
        for r in report["rows"]:
            if r["wire"] in ("MATCH", "RESUB") and r["values"] == "MATCH":
                continue
            lines += ["", f"- `{r['command']}` wire {r['wire']}, values {r['values']}",
                      f"  - Hamlib: `{r['hamlib']['wire']}` values `{r['hamlib']['values']}` error `{r['hamlib']['error']}`",
                      f"  - Swift: `{r['swift']['wire']}` values `{r['swift']['values']}` error `{r['swift']['error']}`"]
        lines.append("")
    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--slice", action="append", default=[], help="slice letter A-H (default: all)")
    parser.add_argument("--json")
    parser.add_argument("--markdown")
    args = parser.parse_args()
    sha, _ = audit.reference_revision()
    reports = []
    for letter in args.slice or list("ABCDEFGH"):
        report = audit_slice(letter)
        reports.append(report)
        wire = sum(r["wire"] == "MATCH" for r in report["rows"])
        values = sum(r["values"] == "MATCH" for r in report["rows"])
        resub = sum(r["wire"] == "RESUB" for r in report["rows"])
        print(f"{report['radio']:<32} wire {wire}/{len(report['rows'])} (+{resub} resub-only)  "
              f"values {values}/{len(report['rows'])}", flush=True)
    if args.json:
        with open(args.json, "w") as f:
            json.dump({"hamlib_sha": sha, "slices": reports}, f, indent=1)
    if args.markdown:
        with open(args.markdown, "w") as f:
            f.write(markdown(reports, sha))


if __name__ == "__main__":
    main()
