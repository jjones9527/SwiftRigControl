# FTDX-3000 antenna control — 2026-11-30

Follow-up: the [2026-12-01 completion audit](ANTENNA_COMPLETION_2026-12-01.md)
adds remaining model paths and records current RX/receiver support. The
measurements below remain historical evidence.

FTDX-3000 now exposes three antenna choices through the Swift controller
and rigctld bridge. Its bridge routing reads menu 032 when ANT3 is selected.
The implementation follows manufacturer command tables and records explicit
differences from the Hamlib 49d0aeb backend; this is not a matching parity slice.

## Manufacturer evidence and behavior

The [CAT reference book, 2006-D](https://yaesu.com/Files/4CB893D7-1018-01AF-FA97E9E9AD48B50C/FTDX3000_CAT_OM_ENG_2006-D.PDF),
printed page 4, defines AN01/AN02/AN03 selection and AN0n0 replies. The
fixed selector and trailing digit must both be zero. Its menu command and
table 2, printed pages 6–7, define EX032 and values 0/1/2 for ANT3 operation.
The [operating manual](https://yaesu.com/Files/4CB893D7-1018-01AF-FA97E9E9AD48B50C/FTDX3000_OM_ENG_EH046H204_1902M-DS-1.pdf),
printed page 115, defines the corresponding TX/RX routes:

| AN selection | Menu 032 | Bridge current / TX | Bridge RX |
| --- | --- | --- | --- |
| 1 | Any | ANT1 | ANT1 |
| 2 | Any | ANT2 | ANT2 |
| 3 | 0, TRX | ANT3 | ANT3 |
| 3 | 1, R3/1 | ANT1 | ANT3 |
| 3 | 2, R3/2 | ANT2 | ANT3 |

Swift `antenna()` returns the AN selection, 1–3, independently of the menu.
The bridge's current field follows the transmit route, matching the intent
of Hamlib's dedicated getter. Its option field is zero. Nonzero generic
setter options reject before I/O. Setters use AN0n followed by existing ID
verification and preserve the menu. No menu write is introduced.

Selection plus conditional menu read owns one CAT transaction. Malformed
AN responses reject before querying a menu. Malformed/missing menu replies
fail rather than inventing a route, and release ownership for queued calls.
The capability and model identity must both match; custom adapters do not
inherit commands from a count or shared meter profile.

## Measured Hamlib differences

Reference: `49d0aeb3d6c6f2dd78623f973e057869ee8fa374`.
[ft3000.c:151–239](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/yaesu/ft3000.c#L151)
registers dedicated antenna paths. The getter checks `strlen >= 7` before
parsing, whereas the documented AN0n0; response has six bytes. It consequently
leaves all antenna fields unknown in this fixture. It also does not read
menu 032. The setter calls the query helper and waits for a response to AN0n.
The fixture deliberately supplies no invented setter echo.

[Raw evidence](FTDX3000_ANTENNA_DIFFERENTIAL_2026-11-30.json) retains all
12 complete cases without normalization:

- Nine reads (three selections × three menu values) are `VALUE-DIFF`.
  Hamlib returns ANT_UNKNOWN for all antenna fields; Swift returns the
  manufacturer-derived routes above. Selected ANT3 adds EX032 on Swift.
- Three writes are classified `SIM-NO-REPLY`: the reference retries AN0n,
  reports communication timeout, and has an explicit captured error.
  Swift sends AN0n and ID, and completes successfully. These are reference
  failures against the no-echo fixture, not passing comparisons.

No traces are empty and no Swift client errors occur. The simulator models
commands and state, not RF behavior. A physical firmware variant may differ;
no claim is made that every device exhibits the simulated reference failures.

## Validation and remaining work

Seven new Swift tests cover 30 cases, including selection, all route/menu
combinations, bounds/options, malformed frames, setter rejection, timeout
recovery and queued calls during successful/invalid/timed-out menu reads.
All 1,574 tests in 128 suites pass without warnings. The parity client build,
public documentation check and four offline Yaesu fixture tests pass.
The FT-950/FTDX-1200 differential regression still matches all eight cases;
existing Kenwood antenna, split and coverage fixture tests also pass.

No hardware was exercised. Hardware should confirm AN selection readback,
menu-dependent routing and error handling on the installed firmware.
FT-2000, FTDX-5000/9000 and FTDX-101 variants still need their own receiver,
RX-only and menu mappings. See the [execution plan](PARITY_EXECUTION_PLAN.md).

## Reproduce

Build HamlibDiffClient in `Tools/SwiftRigControlTools`, then:

```sh
HAMLIB_BUILD="$PWD/.build/HamlibParityReference" python3 Scripts/hamlib-yaesu-antenna-diff.py \
  --radio 'Yaesu FTDX-3000' --json .build/ftdx3000-antenna-differential.json
python3 Scripts/test_hamlib_yaesu_antenna_diff.py
```
