#!/usr/bin/env python3
"""Differential audit for Icom LAN (network) control.

Hamlib's `rigctl -m 3096` (IC-9700 Network, `rigs/icom/network_*.c`) and
SwiftRigControl's `HamlibDiffClient --icom-lan` run the same scenarios against
one simulator, `FakeIcomRadio`, served by the `IcomLANFakeServer` test. The
simulator records every datagram it receives on each of its three sockets.
Both implementations' datagrams are then compared:

  * the sequence of packet kinds on the control and CI-V sockets (idles,
    pings and retransmit requests are timing noise, so only counted), and
  * the bytes of each packet after the 16-byte header, with the fields that
    legitimately differ masked (ids, sequences, timestamps, the local ports a
    connection-info request reports, the client name).

A MATCH means "sends the same handshake the same way to a simulator written
from Hamlib's behaviour", not "works on a radio": the simulator shares the
author's reading of the protocol with the implementation under test.

Usage:

    (cd Tools/SwiftRigControlTools && swift build --product HamlibDiffClient)
    swift build --build-tests
    Scripts/hamlib-icom-lan-diff.py [--json out.json] [--verbose]
"""

import argparse
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
_spec = importlib.util.spec_from_file_location("audit", os.path.join(ROOT, "Scripts", "hamlib-diff-audit.py"))
audit = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(audit)

HAMLIB_MODEL = 3096          # IC-9700 (Network), ic9700net.c
RADIO = "Icom IC-9700"
USER, PASSWORD = "user", "secret"
COMMANDS = ["f", "F 145500000", "f"]

# Scenario name -> (fake radio model advertised, password the client uses, commands, expect a session)
SCENARIOS = [
    ("connect, read, set, close", "IC-9700", PASSWORD, COMMANDS, True),
    ("wrong password", "IC-9700", "wrong", [], False),
    ("radio not advertised", "IC-7610", PASSWORD, [], False),
]

# Packet kinds that depend on timing, not on the protocol.
NOISE = {"idle", "ping", "retransmit"}
# CI-V frames carry the CI-V layer's own conversation, which differs by library.
FRAMES = {"civ-frame"}


# --- classification and masking ---------------------------------------------------

def le16(b, o): return b[o] | b[o + 1] << 8
def le32(b, o): return le16(b, o) | le16(b, o + 2) << 16


def classify(packet, role):
    """Names a packet the way the library's own classifier does."""
    length, kind = le32(packet, 0), le16(packet, 4)
    if kind == 1: return "retransmit"
    if kind == 7: return "ping"
    if length == 0x10:
        return {0: "idle", 3: "probe", 4: "present", 5: "disconnect", 6: "ready"}.get(kind, f"control-{kind}")
    if role == "control":
        return {0x80: "login", 0x60: "login-response", 0x40: "token", 0x90: "connection-info",
                0x50: "status"}.get(length, "capabilities" if length >= 0x42 + 0x66 else f"data-{length:#x}")
    if role == "civ":
        if length == 0x16: return "open-close"
        if packet[0x10] in (0xc0, 0xc1): return "civ-frame"
    return f"data-{length:#x}"


# Offsets (from packet start) that differ legitimately, per kind, with the reason.
# Measured against Hamlib `49e08d4`: every other byte of every handshake packet
# (tokens, inner sequences, credentials, codecs, rates, the open packet) is
# identical, so only the client name and the ports are masked, plus the header's
# sequence and two ids, which are per-connection.
MASKS = {
    "login": [(0x60, 0x70, "client name: hamlib vs SwiftRigControl")],
    "connection-info": [(0x7c, 0x84, "local CI-V and audio ports (ephemeral)")],
    # The envelope of a CI-V frame is compared; the frame itself belongs to the
    # CI-V layer, which the serial differentials cover, and each library
    # asks the radio different questions at connect.
    "civ-frame": [(0x11, 0x400, "length, send sequence and the frame")],
}


def masked(packet, kind):
    body = bytearray(packet)
    body[0x06:0x10] = bytes(10)            # sequence and both ids
    for start, end, _ in MASKS.get(kind, []):
        end = min(end, len(body))
        if start < end:
            body[start:end] = bytes(end - start)
    return bytes(body)


def stream(packets, role):
    """[(kind, packet)] in arrival order."""
    return [(classify(p, role), p) for p in (bytes.fromhex(h) for h in packets)]


# --- running the two sides ---------------------------------------------------------

def run_fake(side, model, civ, body):
    """Starts the simulator, runs `body(control_port)`, returns the packets it received."""
    directory = tempfile.mkdtemp(prefix=f"icom-lan-{side}-")
    files = {name: os.path.join(directory, name) for name in ("port", "stop", "dump")}
    env = dict(os.environ, ICOM_LAN_FAKE_PORTFILE=files["port"], ICOM_LAN_FAKE_STOPFILE=files["stop"],
               ICOM_LAN_FAKE_DUMP=files["dump"], ICOM_LAN_FAKE_MODEL=model, ICOM_LAN_FAKE_CIV=civ)
    server = subprocess.Popen(["swift", "test", "--skip-build", "--filter", "IcomLANFakeServer"],
                              cwd=ROOT, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        deadline = time.time() + 60
        while not os.path.exists(files["port"]):
            if time.time() > deadline or server.poll() is not None:
                raise SystemExit("the fake radio did not start (run `swift build --build-tests` first)")
            time.sleep(0.1)
        time.sleep(0.1)
        with open(files["port"]) as handle:
            port = json.load(handle)["controlPort"]
        outcome = body(port)
    finally:
        open(files["stop"], "w").close()
        try:
            server.wait(timeout=30)
        except subprocess.TimeoutExpired:
            server.kill()
    with open(files["dump"]) as handle:
        return outcome, json.load(handle)


def hamlib_side(port, password, commands):
    cmd = [audit.RIGCTL, "-m", str(HAMLIB_MODEL), "-r", "127.0.0.1",
           "-C", f"net_control_port={port},net_username={USER},net_password={password}"]
    stdin = "".join(c + "\n" for c in commands) + "q\n"
    result = subprocess.run(cmd, input=stdin, capture_output=True, text=True, timeout=90)
    return {"exit": result.returncode, "output": result.stdout.strip().splitlines()}


def swift_side(port, password, commands):
    env = dict(os.environ, ICOM_LAN_USER=USER, ICOM_LAN_PASSWORD=password)
    result = subprocess.run([audit.CLIENT, "--radio", RADIO, "--icom-lan", f"127.0.0.1:{port}"],
                            input="".join(c + "\n" for c in commands), capture_output=True, text=True,
                            env=env, timeout=90)
    return {"exit": result.returncode, "output": [l for l in result.stdout.splitlines() if l != "@@END"]}


# --- comparison --------------------------------------------------------------------

def compare_role(hamlib, swift, role):
    """Differences between two packet streams on one socket."""
    hs = [(k, p) for k, p in stream(hamlib, role) if k not in NOISE | FRAMES]
    ss = [(k, p) for k, p in stream(swift, role) if k not in NOISE | FRAMES]
    findings = []
    hkinds, skinds = [k for k, _ in hs], [k for k, _ in ss]
    if hkinds != skinds:
        findings.append({"role": role, "what": "packet sequence", "hamlib": hkinds, "swift": skinds})
        return findings, {"hamlib": hkinds, "swift": skinds}
    for index, ((kind, hp), (_, sp)) in enumerate(zip(hs, ss)):
        a, b = masked(hp, kind), masked(sp, kind)
        if a != b:
            offsets = [i for i in range(max(len(a), len(b))) if a[i:i + 1] != b[i:i + 1]]
            findings.append({"role": role, "what": f"{kind} #{index} bytes differ", "offsets": [hex(o) for o in offsets],
                             "hamlib": hp.hex(), "swift": sp.hex()})
    noise = {side: {n: sum(1 for k, _ in stream(pk, role) if k == n) for n in sorted(NOISE | FRAMES)}
             for side, pk in (("hamlib", hamlib), ("swift", swift))}
    return findings, {"kinds": hkinds, "noise": noise}


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--json")
    parser.add_argument("--verbose", action="store_true")
    args = parser.parse_args()

    sha, version = audit.reference_revision()
    print(f"reference: {version}")
    results = []
    for name, model, password, commands, expect_session in SCENARIOS:
        civ = "A2"
        h_out, h_dump = run_fake("hamlib", model, civ, lambda port: hamlib_side(port, password, commands))
        s_out, s_dump = run_fake("swift", model, civ, lambda port: swift_side(port, password, commands))
        findings, shape = [], {}
        for role in ("control", "civ"):
            f, sh = compare_role(h_dump[role], s_dump[role], role)
            findings += f
            shape[role] = sh
        results.append({"scenario": name, "findings": findings, "shape": shape,
                        "hamlib": h_out, "swift": s_out,
                        "civ_frames": {"hamlib": h_dump["civFrames"], "swift": s_dump["civFrames"]}})
        status = "MATCH" if not findings else f"{len(findings)} difference(s)"
        print(f"{name}: {status}")
        for finding in findings:
            print("   ", finding["role"], finding["what"], finding.get("offsets", ""))
            if args.verbose:
                print("       hamlib", finding.get("hamlib"))
                print("       swift ", finding.get("swift"))
    report = {"reference": version, "sha": sha, "model": HAMLIB_MODEL, "results": results}
    if args.json:
        with open(args.json, "w") as handle:
            json.dump(report, handle, indent=2)
    return 0 if all(not r["findings"] for r in results) else 1


if __name__ == "__main__":
    sys.exit(main())
