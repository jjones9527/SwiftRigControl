# Serial framing audit: SwiftRigControl vs Hamlib (2026-12-06)

Milestone 6 item "serial framing/baud/flow-control variants".
`Scripts/hamlib-serial-audit.py` compares every catalog radio's
`RadioDefinition` (default baud, stop bits, parity, RTS/CTS, XON/XOFF) with
the serial line Hamlib's backend declares (`rigctl -u`: `Serial speed: min..max
baud, 8N2, ctrl=...`). Declared-capability evidence only: it says both ask for
the same line settings, not that either was confirmed on a radio.

**Measured Hamlib revision:** reference build `91e7b97` (source checkout
`bdd8272`; a rebuild is needed before treating this as current upstream).

## Before and after

First run: 4 of 128 serial radios differed. Three were library mistakes and
are fixed in this change; one is kept and explained.

| Radio | Was | Hamlib | Outcome |
| --- | --- | --- | --- |
| Kenwood TS-850S | default 1200 baud | 4800 only (`ts850.c:111-112`) | Fixed: 4800 (the README already said 4800) |
| Icom IC-92D | default 9600 baud | 38400 only (`ic92d.c:108-109`) | Fixed: 38400; README table updated |
| Ten-Tec RX-320 | RTS/CTS on (`.tentecModern`) | `RIG_HANDSHAKE_NONE` (`rx320.c:84-86`) | Fixed: `.standard` (8-N-1, no flow control) |
| Icom IC-7760 | default 115200 baud | 300..19200 in `rigctl -u` (`ic7760.c:254-255` sets 4800..19200) | Kept; see below |

The IC-7760 shares the IC-7610 command set, and Hamlib allows the IC-7610 up to
115200 (`ic7610.c:273-274`). The IC-7760's own Hamlib range may simply be
copied from an older Icom file. Nothing here settles it, so the 115200 default
stays and the script lists it as intentional until someone checks the radio's
CI-V baud menu.

## Current result

137 catalog radios mapped to a Hamlib model: 128 with a serial line, 9 without (Network link). 127 serial radios match on stop bits, parity, flow control and baud range; 1 differ.

| Radio | Hamlib model | Difference | Status |
| --- | --- | --- | --- |
| Icom IC-7760 | 3092 | default 115200 baud outside Hamlib 300..19200 | default 115200 baud: Hamlib's ic7760.c range is 4800..19200 but the IC-7610, whose command set it shares, allows 115200 over USB; unverified, so left until checked |

Hamlib declares a write or post-write delay for 44 radios (post-write values seen: [1, 2, 5, 10, 20, 25, 30, 50, 80, 100] ms); the library has no per-radio setting for it.

## Not covered

- Hamlib's `write_delay` and `post_write_delay` (44 radios declare one) have
  no per-radio setting in the library. Whether any radio needs one is a
  hardware question, so they are recorded in the JSON, not compared.
- Hamlib's `timeout` and `retry` values are recorded but the library uses its
  own per-protocol timeouts.
- DTR/RTS state at open (Hamlib's `rts_state`/`dtr_state`) is not audited.

## Reproducing

```
(cd Tools/SwiftRigControlTools && swift build --product HamlibDiffClient)
Scripts/hamlib-serial-audit.py --json out.json --markdown out.md
python3 Scripts/test_hamlib_serial_audit.py
```
