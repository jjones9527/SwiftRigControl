# SmartSDR TCP differential: SwiftRigControl vs Hamlib (2026-12-06)

Milestone 6 item "native SmartSDR TCP harness". The eight native SmartSDR
slices (A–H, Hamlib models 23005–23012) were inventory-only because every
other differential harness drives a serial pty. `Scripts/hamlib-smartsdr-diff.py`
now measures them over TCP.

**Measured Hamlib revision:** the reference build reports `91e7b97`; the
source checkout is at upstream `bdd8272`. `rigs/flexradio/smartsdr.c` is
identical in both, but `src/network.c` (the socket flush the backend uses) is
not, so a rebuild at `bdd8272` should be rerun before this is treated as
current. This is a measurement record, not a pin.

**Not hardware evidence.** The "radio" is a fake SmartSDR server written for
this harness. A MATCH means both implementations send the same commands and
read the same replies the same way against a server that follows the S/R
framing in the SmartSDR TCP/IP API notes and the sample capture in
`smartsdr.c`. Nothing here was run against a Flex radio.

## Method

- One fake server per side and slice (`FakeSmartSDR`): banner `V…`/`H…`,
  `C<seq>|cmd` in, `S…` status lines and `R<seq>|<code>|` replies out. It
  tracks frequency, mode, slice-TX flag and interlock state, and enforces the
  radio's `mode_list` (`LSB,USB,AM,CW,DIGL,DIGU,SAM,FM,NFM,DFM,RTTY`), so a
  mode outside it gets a SmartSDR error code.
- Hamlib: `rigctl -m 2300x -r 127.0.0.1:<port> <command>`, one process per
  command; the `sub slice` issued by `rig_open` is dropped.
- SwiftRigControl: `HamlibDiffClient --tcp 127.0.0.1:<port>`, the same rigctl
  command strings through `RigctldCommandHandler`.
- 29 command steps per slice (frequency, eight modes, PTT, CW), state carried
  across steps so gets read back what the sets wrote.

## Result

All eight slices measure identically (the slice number is the only thing that
changes on the wire).

| Measure | Result per slice |
| --- | --- |
| Commands on the wire identical | 26 of 29 (13 before the 2026-12-07 fix) |
| Differ only by Swift's extra per-read `sub slice N` | 0 of 29 (13 before) |
| Wire differences that are real | 3 of 29 |
| Printed values identical | 21 of 29 |

### Findings

1. **Per-read re-subscribe (fixed 2026-12-07).** Swift sent `sub slice N`
   before every frequency, mode and PTT read. Hamlib subscribes once at open and
   only drains the status lines the radio pushes (`smartsdr_get_freq` and
   `smartsdr_get_ptt` call `smartsdr_transaction(rig, NULL)`; the source comment
   says a repeated subscribe "causes audio problems", `smartsdr.c:526`).
   `FlexSmartSDRProtocol` now drains pending status with a 50 ms read and, like
   `smartsdr_open`, waits up to 20 x 100 ms for the first frequency after the
   subscribe. Re-run against the reference build `49e08d4`: 26 of 29 commands
   identical on the wire, none differing only by the re-subscribe; the three
   left are findings 2 and 3 below. Mock-tested; no Flex radio.
2. **Narrow FM (deliberate).** Hamlib sends `mode=FMN`, which is not in the
   radio's `mode_list`, so the radio rejects it and the slice stays on its old
   mode. Swift sends `NFM`. Already documented in `smartSDRMode(for:)`.
3. **`RTTY` and `PKT-FM` (Hamlib bug, we refuse).** Hamlib's `smartsdr_set_mode`
   has no case for them and sends `slice set N mode=(null)`. Swift throws
   unsupported (`RPRT -11`) and sends nothing. We keep the refusal.
4. **Passband width (open, cosmetic).** Hamlib reports the slice's
   `filter_hi` (2800 in the fake). Swift reports its nominal per-mode width
   (2400, 500, 10000). The mode matches in every case; only the second
   `get_mode` line differs. Reading `filter_hi` would need a new
   `FlexSmartSDRProtocol` passband accessor.
5. **CW.** Hamlib refuses `b` unless the rig is in a CW mode
   (`rig_send_morse`: "not in CW/CWR mode"); Swift does the same (`RPRT -1`
   in USB). In CW both send `cwx send "CQ"` with the same text; `stop_morse`
   sends `cwx clear` on both.
6. **Hamlib quirk, no action.** `smartsdr_flush` parses a reply with
   `sscanf(buf, "R%d", &retval)`, which reads the sequence number, not the
   result code, so every transaction after the first reports an error to its
   caller. Callers ignore it, so nothing is visible through rigctl.

## Reproducing

```
make -C ~/Developer/hamlib-build  # rigctl
(cd Tools/SwiftRigControlTools && swift build --product HamlibDiffClient)
Scripts/hamlib-smartsdr-diff.py --json out.json --markdown out.md
python3 Scripts/test_hamlib_smartsdr_diff.py    # fake-server checks, offline
```

`--slice A` runs one slice. A full run takes about two minutes.
