# Kenwood short-AN antenna parity — 2026-11-30

TS-2000, TS-870S, TS-570D and TS-570S now advertise two selectable antennas
and implement their short AN query/set paths through the public controller
and rigctld bridge. Previously their capability/default-format guards blocked
these operations despite Hamlib backend registrations.

## Source evidence

Measured Hamlib revision: upstream master `49d0aeb3d6c6f2dd78623f973e057869ee8fa374`.

- [ts2000.c](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/ts2000.c#L1926),
  [ts870s.c](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/ts870s.c#L676) and
  [ts570.c](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/ts570.c#L1071)
  register antenna setters/getters and declare two-antenna masks. The second
  TS-570 registration is at line 1264.
- [kenwood_set_ant / kenwood_get_ant](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/kenwood.c#L5574)
  use AN1/AN2 writes and a one-digit AN reply for these models, without the
  additional TS-590/890/990 option digits. Swift retains ID verification.
- The shared getter documents TS-2000 AN0 on fixed VHF/UHF bands and maps it
  to logical antenna 1. Swift enables that exception only for TS-2000;
  AN0 remains invalid on the other newly mapped models. Logical 1 in this
  case does not identify an HF antenna connector on the current band.
- [rig_get_ant](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/src/rig.c#L6895)
  initializes separate TX/RX results to unknown. Kenwood sets only the
  selected antenna. [rig_sprintf_ant](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/src/sprintflst.c#L129)
  formats ANT1/ANT2 and ANT_UNKNOWN.

The Kenwood bridge now preserves those names and unknown fields instead of
returning numeric labels and mirroring the selected antenna as separate TX/RX
routing. This also applies to existing mapped TS-480/590/890/990 wire forms.
Swift antenna APIs retain their one-based integer result. Other protocol
families' bridge representations remain separate audits.

## Measured differential

The [raw evidence](KENWOOD_ANTENNA_DIFFERENTIAL_2026-11-30.json) records **17/17
matching cases**, no empty command traces and no reference/client errors:

| Model | Setter cases | Read cases |
| --- | ---: | ---: |
| TS-2000 | 2 | 3, including AN0 |
| TS-870S | 2 | 2 |
| TS-570D | 2 | 2 |
| TS-570S | 2 | 2 |

Matching setters means set-frame lists agree; matching reads means returned
values/query lists agree. It does not certify every verification byte or RF
behavior. Both endpoints use explicit model IDs and AN/startup replies.
Reference cache controls are inherited from the split fixture. The reference
set_ant commands include their required option argument, 0. Earlier commands
missing that argument produced empty traces and are excluded from these totals.

The initial complete read captures exposed ANTn/unknown metadata differences;
the final captures above use the corrected bridge. Raw values are not normalized.

## Validation and limits

Eight new Swift tests cover 63 cases: four factory/bridge paths, index bounds,
malformed reply recovery, model-specific AN0 handling, unsupported options,
unmapped adapters, six existing option-bearing/simple wire forms and queued
read behavior through successful/rejected writes. All **1,560 tests in 126
suites** pass without compiler warnings. Public documentation checks, two
antenna-fixture tests, eight split-fixture tests, seven existing audit tests
and the parity client build pass.

Nonzero generic bridge options reject before I/O. Existing option-preserving
wire forms are unchanged. Catalog antenna counts describe model potential;
this slice does not certify every band-dependent setter restriction, optional
hardware configuration or physical port. No hardware was exercised. Full P07
and P16 work remains in the [execution plan](PARITY_EXECUTION_PLAN.md).

## Reproduce

Build HamlibDiffClient in `Tools/SwiftRigControlTools`, then:

```sh
HAMLIB_BUILD="$PWD/.build/HamlibParityReference" python3 Scripts/hamlib-kenwood-antenna-diff.py \
  --json .build/kenwood-antenna-differential.json
python3 Scripts/test_hamlib_kenwood_antenna_diff.py
```
