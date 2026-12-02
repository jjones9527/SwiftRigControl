# Icom AGC follow-up — 2026-11-30

This P06 pass enables IC-905 and IC-9100 AGC speed reads/writes. Both use
CI-V `16 12` with FAST = `01`, MID = `02`, SLOW = `03`. OFF and AUTO
remain rejected before I/O. These are software-validated mappings; no new
hardware verification is claimed.

## Evidence and implementation

| Model | Primary evidence | Hamlib 49d0aeb comparison |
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

The setter comparison against Hamlib 49d0aeb covers six cases: all three IC-905 frames and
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
  backend-derived write mappings are not newly checked against manufacturer tables.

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

IC-703/706MKIIG reject OFF/MID/AUTO. R75 rejects MID/AUTO. This batch
initially left its separate S-FAST state unavailable; the completion pass
below now represents it explicitly and implements both directions.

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

## Superfast and Xiegu completion pass

`AGCSpeed.superfast` now has the stable Codable raw string `SUPERFAST`.
IC-R75 maps it to wire byte 1 and rigctld enum 1, distinct from FAST's
wire/enum 2. Numeric and named bridge requests round-trip. Yaesu, Kenwood,
Elecraft and other mapped CI-V models reject the new speed unless explicitly
listed in their model table. Existing Codable strings are unchanged;
applications with exhaustive `AGCSpeed` switches must add the new case.
The existing integer timing-estimate properties return 0 (unspecified) for
SUPERFAST; no generic millisecond time constant is claimed for that state.

| Model | Primary-author evidence | Current mapping |
| --- | --- | --- |
| X6200 | [Radioddity firmware V1.0.6 CI-V implementation](https://radioddity.s3.amazonaws.com/2025-06-20_Xiegu_X6200_CI-V_Implementation_of_Firmware_V1.0.6.pdf), pp.7–8 | OFF=0, FAST=1, SLOW=2, AUTO=3; read and write tables agree. MID/SUPERFAST rejected. Other firmware has not been independently hardware-tested. |
| X6100 | [Radioddity Extended Manual v1.1.8](https://radioddity.s3.amazonaws.com/2024-09-09_Extended_manual_for_Xiegu_X6100_-_V1.1.8.pdf), pp.33/119 | OFF=0 and FAST=1 enabled. Page 119 labels 2/3 MID/SLOW, while p.33 lists OFF/FAST/SLOW/AUTO. No assumption that X6200 or G90 bytes apply to X6100. |

X6100 MID/SLOW/AUTO writes and replies 2/3 remain unavailable. This is a
specific conflicting-reference exception, not a completed AGC mapping or a
claim that those modes are absent from the radio. Resolve it with a corrected
primary table or a trace tied to firmware version, front-panel label and
raw CI-V reply. A safe capture changes modes on the front panel and sends
only `FE FE A4 E0 16 12 FD` (substitute the configured CI-V address); record
the full reply for OFF, FAST, SLOW and AUTO plus APP/BASE versions. Do not
test ambiguous set bytes as a substitute for identifying the query response.

The final software suite passes **1,509 tests in 119 suites**. Tests cover
all enabled states through factories and the bridge, unmapped speeds,
strict malformed replies, rejected writes and subsequent successful queries,
SUPERFAST Codable stability and rejection on eight other model/family
representatives. Hardware suites skip without configured devices.

Seven additional setter comparisons produce three exact matches (R75
SUPERFAST, X6200 OFF, X6100 OFF) and four deliberate corrections (X6200
FAST/SLOW/AUTO and X6100 FAST). Hamlib's generic fallback emits 2/3/6 for
X6200 FAST/SLOW/AUTO; the primary table specifies 1/2/3. Captured frames:

- [R75 superfast](ICOM_R75_SUPERFAST_SET_MATRIX_2026-11-30.json)
- [X6200](XIEGU_X6200_AGC_SET_MATRIX_2026-11-30.json)
- [X6100 verified subset](XIEGU_X6100_AGC_SET_MATRIX_2026-11-30.json)

These ACK fixtures compare outgoing frames only. Manufacturer-reply Swift
tests validate decoding. No simulated success is a hardware-verification
claim.

## Remaining boundaries

Seven of the eight P06 model tables are implemented for their documented
speed states. X6100's ambiguous pair and all new hardware-validation claims
remain open. Continue catalog-wide receiver-setting comparisons and
P04/P05/P07 targeting, level and antenna audits in the
[execution plan](PARITY_EXECUTION_PLAN.md). Completing this AGC pass does
not complete the catalog-wide parity plan.
