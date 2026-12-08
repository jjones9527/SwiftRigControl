# Refused operations: what Hamlib does with them (2026-12-07)

Milestone 3 part 3 (the model-by-direction audit) and Milestone 9. **Measured Hamlib revision:**
upstream master `8fbfedd`; `rigctl` reports `SHA=8fbfedd`.

## Method

1. `Scripts/hamlib-coverage.py --directions` drove every catalog radio (130 models) through
   `HamlibDiffClient` built from `parity/m9-close`, against a fake radio that only acknowledges
   ([`HAMLIB_OPERATIONS_8fbfedd_2026-12-07.json`](HAMLIB_OPERATIONS_8fbfedd_2026-12-07.json)).
   Every operation Hamlib declares for the model is tried in both directions.
2. `Scripts/hamlib-refused-rows.py` took each operation we refuse (`no`) and ran the same command
   through `rigctl` for the same model against the same fake
   ([`HAMLIB_REFUSED_ROWS_2026-12-07.json`](HAMLIB_REFUSED_ROWS_2026-12-07.json)).

```
HAMLIB_BUILD=$HOME/Developer/hamlib-build HAMLIB_DIFF_CLIENT=<client> python3 Scripts/hamlib-coverage.py \
    --directions --json coverage.json
HAMLIB_BUILD=$HOME/Developer/hamlib-build python3 Scripts/hamlib-refused-rows.py \
    --coverage coverage.json --json refused.json
```

The script exits non-zero while any row Hamlib writes for has no disposition. It exits 0 on this
data.

## Coverage against the previous snapshot

| Outcome | [Earlier 2026-12-07](HAMLIB_OPERATIONS_HEAD_2026-12-07.json) | This run |
| --- | ---: | ---: |
| Accepted and written (`yes`) | 5,171 | 4,855 |
| Written, no reply from the fake (`attempt`) | 4,453 | 4,809 |
| Refused (`no`) | 897 | 857 |
| Answered by the bridge or locally | 390 | 390 |

The 341 rows that moved from `yes` to `attempt` are Icom and Xiegu function reads: a bare ACK is no
longer read as "on" (`icom.c:7738` needs the status byte too). Four are TS-990S XIT writes, which
now read `RF` first (PR #81). 44 rows are no longer refused: `TRANSCEIVE` on ten Icoms (20), the
IC-910H band scope (2), the `KEYERTYPE` probe (6; it now sends a name, as `rigctl` requires), and
IC-7400, IC-746PRO and IC-R75 parameters (16, PR #81). Four are newly refused: SDR-Console RIT/XIT
switches (PR #81), for which Hamlib also has no working path. PowerSDR and Thetis RIT/XIT, which
PR #81 had also removed, were restored in this pass: Hamlib writes `RT1;`/`XT1;` for them.

## What Hamlib does with the 857 refused rows

| Verdict | Rows | Meaning |
| --- | ---: | --- |
| `hamlib-refuses` | 367 | Hamlib advertises the operation but writes nothing and errors |
| `hamlib-local` | 114 | Hamlib answers from its own state without writing |
| `hamlib-fails` | 192 | Hamlib sends frames (usually reads) and then errors against the fake. Not proof of a working path |
| `hamlib-writes` | 184 | Hamlib writes and reports success. Each has a disposition below |

### Dispositions of the 184 written rows

| Disposition | Rows | Items |
| --- | ---: | --- |
| Deferred (recorded decision) | 90 | Icom scope streaming `SPECTRUM*` (62, Phase 6); Icom `ANN` and Yaesu/Flex `BANDSELECT` (26, Milestone 4 close-out: needs a string/enum parameter API); TH-D72 `TIME` (2, reply layout unknown) |
| Owner decision: new `Mode` cases (added 2026-12-07, `IcomNewModeTests`) | 30 | `PSK`/`PSKR` on IC-7600, IC-7610, IC-7760, IC-7800, IC-7850/7851; IC-F8101 `USBD1-3`/`LSBD1-3`; IC-R30/IC-R8600 `P25`, `DPMR`, `DCR`, `NXDN-N`, `NXDN-VN`; IC-R75/IC-R9500 `AMS` |
| Ported from Hamlib source (done 2026-12-07, mock-tested) | 39 | FT-817/818/857/857D/897/897D split (`02`/`82`) and clarifier (`05`/`85`, `F5`), 16 rows (`857a059`, `YaesuPortableSplitClarifierTests`); Orion/Orion II RIT/XIT (`*RMR`/`*RMX`, 8, `450a08f`, `TenTecOrionRITXITTests`); Jupiter PTT, split and IF (4, `450a08f`, `TenTecJupiterPortTests`); PowerSDR/Thetis `MUTE`/`SQL` (`ZZMA`/`ZZSO`, 4) and SDR-Console `RFPOWER`/`BKIN_DLYMS` (2) (`e3cfbd7`, `SDRClientPortTests`); FT-100 split, FT-891 split mode, FT-920 `TUNER`, FTX-1 `DUAL_WATCH`, Eagle RF read (1 each, `db95146`, `SingleRowPortTests`). The JSON keeps `disposition: port` as the measurement record |
| Needs a manual | 13 | IC-706MKIIG/IC-F8101 break-in (`16 47`); IC-R30 `ANL` and IC-R6 `AFLT` (`1A 00`, which writes memory on other Icoms); IC-9100 `SCOPE`; IC-2730 split (3); IC-R8600, TS-450S, TS-850S CW pitch; RX-320 IF |
| Needs a radio | 2 | TM-D710/V71 `TBURST` keys the transmitter |
| Intentional | 10 | FT-857/897 `RTTY` (DIG is a data mode; the sub-mode is a menu setting), FT-857 `WFM` (Hamlib sends the FM code), TH-D72 `SQL` (Hamlib's setter sends the power command), IC-7200 CTCSS (no FM mode), uSDX `V VFOB` (Hamlib only reads `IF`) |

The deferred `RTTY` rows on the FT-817/818 (Hamlib writes the DIG MODE EEPROM byte) and the
FT-857 `ATT`/`PREAMP` rows (per-band EEPROM bytes) fall under the deferred FT-817/857 EEPROM writes;
Hamlib's run errored on them, so they are counted as `hamlib-fails`.

Checked from manuals while doing this: the IC-7100 has no top-level `12` antenna command
(`IC-7100 CIV.pdf`), so its refused `get_ant` matches a real radio, and Hamlib's read is rejected.

## What this does not show

The fake only acknowledges. A `hamlib-fails` or `hamlib-refuses` row may still work against a real
radio that answers reads. Nothing here ran against a radio.
