# Yaesu antenna parity — 2026-11-30

Follow-up: the [2026-12-01 completion audit](ANTENNA_COMPLETION_2026-12-01.md)
adds remaining model paths and records current RX/receiver support. The
measurements below remain historical evidence.

FT-950 and FTDX-1200 now expose two-antenna selection/readback through the
Swift controller and rigctld bridge. The [FTDX-3000 follow-up](FTDX3000_ANTENNA_PARITY_2026-11-30.md) adds a third model; the [FT-2000 follow-up](FT2000_ANTENNA_PARITY_2026-11-30.md) adds TX1/2 and RX-flag reads. Other Yaesu models remain explicitly
unmapped for this feature; capability counts alone never enable family inheritance.

## Evidence

- Manufacturer [FT-950 CAT guide](https://www.yaesu.com/Files/4CB893D7-1018-01AF-FA97E9E9AD48B50C/FT-950_CAT_Manual_ENG.pdf)
  and [FTDX-1200 CAT guide](https://www.yaesu.com/Files/4CB893D7-1018-01AF-FA97E9E9AD48B50C/FTDX1200_CAT_OM_ENG.pdf),
  printed page 4: fixed selector 0, setters AN01/AN02, query AN0,
  replies AN010/AN020 including the fixed trailing zero. Swift validates
  the whole reply, rejecting wrong selectors, widths, indices and option digits.
- Hamlib upstream master `49d0aeb3d6c6f2dd78623f973e057869ee8fa374` registers
  [FT-950](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/yaesu/ft950.c#L284)
  and [FTDX-1200](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/yaesu/ft1200.c#L324)
  antenna hooks with two-antenna masks. Neither marks antenna targeting available.
- [newcat_set_ant/get_ant](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/yaesu/newcat.c#L3932)
  use AN0n/AN0 and mirror the selected antenna into the TX/RX result fields.
  The bridge follows those ANTn labels and mirrored values. This is Hamlib
  compatibility metadata, not a measurement of independent physical routes.
- The [FTDX-1200 operating guide](https://www.yaesu.com/Files/4CB893D7-1018-01AF-FA97E9E9AD48B50C/FTDX1200_OM_ENG_EH058H204_1703D-HS-2.pdf),
  printed page 44, documents ANT2 receive-only menu configuration. Selection
  leaves that menu unchanged; this API does not configure or report it.

## Validation

[Raw differential evidence](YAESU_ANTENNA_DIFFERENTIAL_2026-11-30.json):
8/8 matching cases, two setters and two reads per model. No empty traces or
reference/client errors. Reads compare query lists and raw values; setters
compare set-frame lists. This does not certify all startup/verification bytes.
Explicit fixtures supply model IDs, AN0n0 replies, startup queries and state
transitions; unknown queries receive no invented data. The harness checks the
source/build pin, process failures, timeouts and empty traces through shared
reference helpers. Cache controls are inherited from the split harness.

Seven new Swift tests cover 32 cases: factory/controller/bridge paths,
invalid indices/options, strict parsing, rejection recovery, unmapped models
and adapters, and queued frequency calls across successful/malformed reads.
All 1,567 Swift tests in 127 suites pass without warnings. The parity client
build, public documentation check and two offline Yaesu fixture tests pass.
No hardware was exercised.

## Remaining implementation order

| Models | Next evidence and implementation work |
| --- | --- |
| FTDX-3000 | Implemented in the [follow-up](FTDX3000_ANTENNA_PARITY_2026-11-30.md), including menu-aware routes and explicit reference differences; hardware pending. |
| FT-2000 | TX1/2 control and RX-only flag readback implemented in the [FT-2000 follow-up](FT2000_ANTENNA_PARITY_2026-11-30.md). A provisional RX-input setter was added in the [completion audit](ANTENNA_COMPLETION_2026-12-01.md); its disable semantics and FT-2000 applicability remain unestablished pending hardware. |
| FTDX-5000/9000 | Map receiver targeting, four TX choices and RX-only choice 5. Preserve receiver selection and menu settings. |
| FTDX-101D/MP | Verify each variant and firmware-dependent ANT3/menu routing; the shared backend marks antennas targetable. |
| FT-710/FTDX-10 and other Yaesu entries | Hamlib hooks are absent on these two models; check manufacturer commands individually before adding support. |

This remains part of P07/P16 in the [execution plan](PARITY_EXECUTION_PLAN.md).
The current one-based count cannot by itself describe sparse RX-only choices
or independent TX/RX routes. Extend routing metadata only when the next
model's command evidence establishes what the API must represent.

## Reproduce

Build HamlibDiffClient in `Tools/SwiftRigControlTools`, then:

```sh
HAMLIB_BUILD="$PWD/.build/HamlibParityReference" python3 Scripts/hamlib-yaesu-antenna-diff.py \
  --json .build/yaesu-antenna-differential.json
python3 Scripts/test_hamlib_yaesu_antenna_diff.py
```
