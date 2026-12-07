# Radio parameters (`P`): SwiftRigControl vs Hamlib (2026-12-07)

Milestone 4 follow-up. Milestone 4 shipped `set_parm`/`get_parm` with wire
fixtures only; this is the differential it was owed.
`Scripts/hamlib-parameter-diff.py` drives Hamlib's `rigctl` and
`HamlibDiffClient` through the same `P <PARM> <value>` commands against a
CI-V ACK radio (`hamlib-set-matrix.py`) and compares the frames each wrote.
Evidence: [HAMLIB_PARAMETERS_2026-12-07.json](HAMLIB_PARAMETERS_2026-12-07.json).

**Measured Hamlib revision:** `rigctl` reports `SHA=49e08d4` (built from
upstream `bdd8272`, a merge commit).

## Result

14 Icom models (every model in `IcomParameterManifest`, with the IC-7850 and
IC-7851 as separate rows of Hamlib model 3075), 20 commands each (11 parameters
at their boundary values): **280 comparisons, 130 identical frames, 150 refused
by both sides before any I/O, 0 differences.**

| Model | Identical | Both refuse |
| --- | ---: | ---: |
| IC-7000 | 3 | 17 |
| IC-705 | 13 | 7 |
| IC-7100 | 10 | 10 |
| IC-7300 | 12 | 8 |
| IC-7300MK2 | 12 | 8 |
| IC-756PROIII | 8 | 12 |
| IC-7600 | 8 | 12 |
| IC-7610 | 8 | 12 |
| IC-7760 | 3 | 17 |
| IC-7850 | 8 | 12 |
| IC-7851 | 8 | 12 |
| IC-905 | 13 | 7 |
| IC-9700 | 14 | 6 |
| IC-R8600 | 10 | 10 |

"Both refuse" is the check that matters for gating: the parameter set this library exposes is
exactly the set Hamlib's `has_set_parm` mask and `extcmds` rows allow, per model. Error text is not
compared (Hamlib prints `Protocol error`, we print `RPRT -8`).

## Not covered

- **`p` (get_parm).** A read needs a reply shaped like the radio's, so a generic ACK radio cannot
  exercise it. `IcomParameterWireTests` has the parse fixtures; a differential would need per-model
  simulators.
- **Non-Icom parameters** (TH-F6A/F7E, TM-D710/V71, TH-D72/D74 APO and TIME). Those are `th.c`,
  `tmd710.c` and `thd72.c` text commands, wire fixtures only.
- **Hardware.** Nothing here ran against a radio.

## Harness change

The ACK radio now answers the Icom power-status query (`18`) with "on". The IC-R8600's open path reads
an ACK there as "powered off", so its first run reported Hamlib refusing every command (10 spurious
differences). The change affects only models whose open checks power status.
