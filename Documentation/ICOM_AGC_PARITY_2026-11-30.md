# Icom AGC follow-up — 2026-11-30

This P06 pass enables IC-905 and IC-9100 AGC speed reads/writes. Both use
CI-V `16 12` with FAST = `01`, MID = `02`, SLOW = `03`. OFF and AUTO
remain rejected before I/O. These are software-validated mappings; no new
hardware verification is claimed.

## Evidence and implementation

| Model | Primary evidence | Pinned Hamlib 49d0aeb comparison |
| --- | --- | --- |
| IC-905 | [CI-V Reference Guide, revision 2](https://www.icomjapan.com/support/manual/3792/), p.5, `16 12` | `rigs/icom/ic905.c:174–179` has the same private table. The previous backlog incorrectly described it as missing. |
| IC-9100 | [Instruction Manual, revision 2a](https://www.icomjapan.com/support/manual/1463/), p.185, `16 12` | `rigs/icom/ic9100.c` lacks a private AGC table. Generic `icom.c` fallback uses public enum-like defaults that conflict with the manual. Manufacturer bytes take precedence. |

The existing `SupportsAGC`, controller and rigctld level paths use these
tables without adding a new public API. Hamlib API values remain FAST = 2,
MID = 5, SLOW = 3 at the bridge boundary; those integers are translated to
the distinct CI-V bytes. AGC applies to the selected receiver; this pass
does not add receiver targeting to the AGC API.

The shared single-byte `16` function reader now requires exactly one value
byte and the requested subcommand. Extra bytes, missing data, wrong
commands/subcommands, unmapped values and NAK replies fail rather than
being accepted as valid AGC state.

Tests instantiate the real radio factories and check every speed in both
directions, unsupported/no-I/O requests, malformed replies, rejected writes
followed by successful queries, and rigctld enum translation in both
directions. The full Swift suite passes **1,497 tests in 116 suites**;
hardware suites skip without configured devices. Public DocC and the seven
offline audit regressions also pass.

The pinned setter comparison covers six cases: all three IC-905 frames and
IC-9100 SLOW match. IC-9100 FAST/MID deliberately differ: Hamlib emits
`02`/`05`, while Swift emits the manufacturer's `01`/`02`. These two
differences are corrections, not exact Hamlib matches. The
[captured set-frame matrix](ICOM_AGC_SET_MATRIX_2026-11-30.json) retains both
sides. This ACK fixture compares outgoing set frames; read-value validation
comes from the Swift manufacturer-reply tests above.

Reproduce after rebuilding HamlibDiffClient:

```sh
HAMLIB_BUILD="$PWD/.build/HamlibParityReference" python3 Scripts/hamlib-set-matrix.py \
  --framing civ --model 'IC-905=3090:ack:Icom IC-905' \
  --model 'IC-9100=3068:ack:Icom IC-9100' --json /tmp/icom-agc-sets.json \
  -- 'L AGC 2' 'L AGC 5' 'L AGC 3'
```

## Receiver-setting evidence review

The [receiver-setting exception table](RECEIVER_SETTINGS_PARITY_2026-11-30.md)
now records the reviewed manufacturer sources:

- IC-7200 Advanced Instructions omit CTCSS `1B` commands from the complete
  command table. Tone/SQL reads and writes remain unavailable despite
  Hamlib's generic hooks and null tone list.
- IC-F8101 CI-V Information for firmware 4.08 or later lists no tuning-step
  command. Both directions remain unavailable within that evidence scope.
- IC-718's manual lists `10` as a set command but supplies no Hz-to-code
  table or read command. The shared backend's code `01` alias for three
  values remains unresolved. The getter stays unavailable; existing
  backend-derived write mappings are not newly manufacturer-verified.

No-I/O regressions cover these excluded directions using actual factories.
This classification is not a hardware probe or a claim about undocumented
commands or other firmware revisions.

## Legacy-model follow-up

The next P06 batch enables four further models using their individual manuals:

| Model | Manufacturer command-table evidence | Supported public speed → wire byte |
| --- | --- | --- |
| IC-703 | [Instruction Manual](https://www.icomamerica.com/support/manual/2848/), p.72, `16 12` | FAST → 1, SLOW → 2 |
| IC-706MKIIG | [Japanese Instruction Manual, revision 7a](https://www.icom.co.jp/support/manual/2471/), p.72, `16 12` | FAST → 1, SLOW → 2 |
| IC-R75 | [Instruction Manual, revision 5](https://www.icomjapan.com/support/manual/2920/), p.41, `16 12` | OFF → 0, FAST → 2, SLOW → 3 |
| IC-R9500 | [Instruction Manual, revision 03](https://www.icomjapan.com/support/manual/1402/), p.13-4, `16 12` | OFF → 0, FAST → 1, MID → 2, SLOW → 3 |

The R75 download page identifies serial ranges 120XXXX, 180XXXX and 190XXXX;
other production revisions have not been independently checked in this pass.
The 706MKIIG mapping is checked specifically against its Japanese model
manual, not inferred from a different IC-706 variant.

IC-703/706MKIIG reject OFF/MID/AUTO. R75 rejects MID/AUTO; its separate
S-FAST wire value 1 cannot be expressed by the current `AGCSpeed` enum and
is rejected on read rather than mislabeled FAST. The bridge now rejects
`L AGC 1` and `L AGC SUPERFAST` without writing on all models. Previously
these requests silently selected FAST. Adding a public superfast case and
model availability is still required before claiming complete R75 AGC parity.

All supported speeds are exercised through real factories in wire and bridge
tests. Unmapped reply codes, unsupported speeds, malformed data and subsequent
successful queries are covered. The latest full suite passes **1,502 tests in
117 suites**, with no build warnings. Hardware remains unverified.

The 11 additional valid setter comparisons produce five exact matches
(R75 OFF/FAST/SLOW and R9500 OFF/SLOW) and six deliberate corrections:
703/706MKIIG FAST/SLOW use 1/2 instead of Hamlib's generic 2/3; R9500
FAST/MID use 1/2 instead of 2/5. Captured matrices preserve both sides:

- [IC-703/IC-706MKIIG](ICOM_TWO_SPEED_AGC_SET_MATRIX_2026-11-30.json)
- [IC-R75](ICOM_R75_AGC_SET_MATRIX_2026-11-30.json)
- [IC-R9500](ICOM_R9500_AGC_SET_MATRIX_2026-11-30.json)

These compare ACKed outgoing frames, not RF behavior or reference readback.
Reproduce with the set-matrix command above using model IDs 3055/3011
(AGC enum requests 2/3), 3039 (0/2/3), and 3066 (0/2/5/3).

## Next work

X6100/X6200 P06 mappings still require manufacturer evidence and retain their
no-write guards. IC-R75 superfast remains an explicit API gap. Continue
catalog-wide receiver-setting comparisons and P04/P05/P07 targeting, level
and antenna audits in the [execution plan](PARITY_EXECUTION_PLAN.md).
