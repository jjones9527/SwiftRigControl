# FT-2000 antenna control and RX-input readback — 2026-11-30

Follow-up: the [2026-12-01 completion audit](ANTENNA_COMPLETION_2026-12-01.md)
adds remaining model paths and records current RX/receiver support. The
measurements below remain historical evidence.

FT-2000 now exposes its two transmit antenna choices through the controller
and rigctld bridge. Readback decodes the dedicated RX-input flag rather than
assuming receive and transmit always use the same connector.

## Evidence and implemented behavior

The manufacturer [CAT reference EH025H124](https://www.yaesu.com/Files/4CB893D7-1018-01AF-FA97E9E9AD48B50C/FT-2000_CAT_MANUAL_ENG_EH025H124.pdf),
printed page 4, defines a fixed selector 0, transmit choices 1/2 and a
separate RX flag in the AN reply. The reply has the form AN0tf; where t is
1/2 and f is 0/1. Swift validates the full width, selector and both fields.

| Reply | Swift antenna result | Bridge current / TX | Bridge RX |
| --- | ---: | --- | --- |
| AN010; | 1 | ANT1 | ANT1 |
| AN011; | 1 | ANT1 | ANT5 |
| AN020; | 2 | ANT2 | ANT2 |
| AN021; | 2 | ANT2 | ANT5 |

The bridge option is zero. ANT5 identifies the dedicated RX input, following
the reference backend's RX mask; it is not a fifth transmit connector.
Setters use AN01/AN02 plus existing ID verification. The catalog count is
2. Index 5, indices outside 1–2 and nonzero bridge setter options reject
before I/O. Custom capabilities cannot enable a mismatched profile.

Measured Hamlib revision: upstream master `49d0aeb3d6c6f2dd78623f973e057869ee8fa374`:

- [ft2000.h:119](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/yaesu/ft2000.h#L119)
  declares two TX antennas;
  [ft2000.c:223](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/yaesu/ft2000.c#L223)
  adds ANT5 to the RX mask and registers antenna hooks at lines 314–315.
- [newcat.c:3932/4023](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/yaesu/newcat.c#L3932)
  sends AN0n and queries AN0. Its getter reads the transmit choice but
  ignores the final RX flag, then mirrors the transmit antenna into RX.
  Swift deliberately decodes that flag using the manufacturer table.

## Differential and validation

[Raw evidence](FT2000_ANTENNA_DIFFERENTIAL_2026-11-30.json) records six
complete cases: four MATCH (two RX-off reads and two setters), and two
VALUE-DIFF (RX-on reads). All command traces are nonempty, with no reference
or Swift client errors. Raw values remain unnormalized. The two differences
are intentional manufacturer-backed RX metadata corrections, not matches.

Set comparisons cover setter frames, not every verification byte. The
fixture supplies explicit IDs, AN/startup replies and RX-off setter state.
It does not establish what AN01/AN02 do to an already active RX input.
Seven new Swift tests cover 23 cases: factory/controller/bridge paths,
RX flag combinations, sparse-index and option rejection, strict parsing,
rejection/timeout recovery, capability mismatch and queued calls during
successful/invalid routing reads. All 1,581 tests in 129 suites pass without
compiler warnings. Public documentation, the parity client build, five
Yaesu fixture checks and existing Kenwood/split/coverage checks pass.

## Remaining work

> **Superseded in part (2026-12-01):** the [completion audit](ANTENNA_COMPLETION_2026-12-01.md)
> added a provisional `setReceiveAntenna(_:vfo:)` for FT-2000 with read-before-write
> and a verified postcondition. The open questions below still apply: the
> setter is not manufacturer-established for FT-2000 and is not hardware-verified.

The CAT table lists AN05 for the RX input. Absolute enable/disable behavior,
repeat-command semantics and interaction with AN01/AN02 are not established
by this slice. It stays outside the generic contiguous-index API instead
of advertising nonexistent transmit choices 3/4. A future RX setter needs
those semantics verified and a suitable routing API. No hardware was used;
FT-2000D and other dual-receiver models have not inherited this mapping.
FTDX-5000/9000 and FTDX-101 variants remain separate antenna audits in the
[execution plan](PARITY_EXECUTION_PLAN.md).

## Reproduce

Build HamlibDiffClient in `Tools/SwiftRigControlTools`, then:

```sh
HAMLIB_BUILD="$PWD/.build/HamlibParityReference" python3 Scripts/hamlib-yaesu-antenna-diff.py \
  --radio 'Yaesu FT-2000' --json .build/ft2000-antenna-differential.json
python3 Scripts/test_hamlib_yaesu_antenna_diff.py
```
