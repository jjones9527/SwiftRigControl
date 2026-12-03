# Hamlib-unit levels — 2026-12-02

Completion-plan Milestone 3, part 1. Reference: Hamlib upstream master
`49d0aeb`. Evidence: `Scripts/hamlib-set-matrix.py` captures of the frames
Hamlib writes for each level and model, compared with our frames for the
same commands (`(ours)` rows).

## API

`HamlibLevel` names the `RIG_LEVEL_*` settings that had no SwiftRigControl
API, plus VOX delay and IF shift (whose older APIs use a per-radio 0–100
scale): `VOXDELAY`, `BKINDL`, `ANTIVOX`, `PBT_IN`, `PBT_OUT`, `NOTCHF`,
`NOTCHF_RAW`, `AGC_TIME`, `APF`, `SLOPE_LOW`, `SLOPE_HIGH`, `USB_AF`, `METER`,
`IF`, `BAL`, `BAND_SELECT`. Values use Hamlib's units. (2026-12-03: renamed from
`BALANCE` to Hamlib's `BAL`; Kenwood slope added, see
[coverage 2026-12-03](HAMLIB_COVERAGE_2026-12-03.md).)

```swift
try await rig.setLevel(.voxDelay, value: 5)      // tenths of a second
let pbt = try await rig.level(.pbtInner)         // 0.0 ... 1.0
let levels = await rig.writableHamlibLevels
```

Availability is the intersection of what the model's Hamlib backend declares
(`has_get_level` / `has_set_level`, recorded in the generated
`HamlibLevelManifest.swift`; regenerate with
`Scripts/generate-hamlib-level-manifest.py`) and what the protocol family
encodes. Anything else fails before I/O. The rigctld bridge uses the same
gating for `L` / `l` and for the `dump_state` level masks, so VOXDELAY and
IF no longer answer `RPRT -11`.

## Results

| Family | Models captured | Frames Hamlib sends | Identical | Notes |
| --- | ---: | ---: | ---: | --- |
| Icom / Xiegu | 12 | 80 | 80 | `14 xx` BCD levels, AGC_TIME table, per-model `1A 05` VOXDELAY / USB_AF |
| Yaesu newcat | 11 | 88 | 83 | 5 anti-VOX rows differ only because `simyaesu` identifies as an FT-991 (`ID570`) |
| Kenwood / Flex / Lab599 | 16 | 25 | 25 | VD, RM, USB AF (EX), `ZZIT` |

In every case where Hamlib refuses a value or level before sending, we send
nothing too.

## Deliberate differences from Hamlib

- **Icom AGC_TIME index**: Hamlib writes the index as a raw byte but reads BCD;
  the CI-V guides specify BCD, used both ways (indices 10–13 differ).
- **Yaesu VOX delay readback (ms models)**: Hamlib's getter divides by 10,
  inconsistent with its setter (×100) and rig.h's tenths; we divide by 100.
- **FTDX-101 METER readback**: Hamlib reads the first digit after `MS`, which
  the FTDX-101 format fixes at 0; we read the digit the setter writes.
- **FT-950 METER PO**: Hamlib returns success without sending; we reject.
- **Icom IF**: Hamlib sends the integer unscaled, so on Icom it is the raw
  0–255 knob position, not Hz. We follow Hamlib.

## Not yet ported

- Kenwood SLOPE_LOW / SLOPE_HIGH (TS-2000, TS-480, TS-590 slope tables and the
  data-filter-width menu).
- FTX-1 levels (separate backend), FTDX-9000 IF (no `max_ifshift`, so Hamlib
  clamps to 0), FTDX-101 USB_AF (Hamlib sets and reads different menus).
- Yaesu newcat AGC_TIME / PBT / APF are not declared by Hamlib for newcat.

Function gaps (TONE, TSQL, LOCK) are Milestone 3 part 2. The 2026-12-01
coverage counted declared functions; captures show Hamlib itself refuses
TONE/TSQL on the TS-450S/690S and everything on the FT-1000MP and SDR-Console.
The genuine gaps are the binary Yaesus (FT-817/857/897, FT-847, FT-100), the
TM-D710 and TH-D72 families, TH-F6A LOCK, Orion LOCK and the FTX-1.

## Reproduce

```sh
(cd Tools/SwiftRigControlTools && swift build --product HamlibDiffClient)
(cd .build/HamlibParityReference/simulators && make simic7300 simft710 simts590 ...)
HAMLIB_BUILD="$PWD/.build/HamlibParityReference" python3 Scripts/hamlib-set-matrix.py \
    --framing civ --model "IC-7300=3073:ack:Icom IC-7300" -- "L BKINDL 10" "L PBT_IN 0.5"
```
