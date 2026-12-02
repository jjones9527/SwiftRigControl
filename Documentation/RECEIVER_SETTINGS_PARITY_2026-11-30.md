# Receiver settings and DCD parity — 2026-11-30

Reference: [Hamlib 49d0aeb](https://github.com/Hamlib/Hamlib/commit/49d0aeb3d6c6f2dd78623f973e057869ee8fa374), built locally from source. This pass implements the missing common receiver-setting APIs and rigctld commands, expands DCD, and resolves the original ID-52/PLUS and Orion II identities. It does **not** establish complete radio parity or hardware verification.

## Public API and bridge

`SupportsReceiverSettings` exposes separate model-specific readable/writable sets. `RigController.receiverSetting(_:vfo:)` and `setReceiverSetting(_:value:vfo:)` enforce those sets and connection state. `RepeaterShift` adds typed direction helpers; magnitude remains a separate setting. Values are uncached, except Pegasus's explicitly local software increment.

```swift
let readable = await rig.readableReceiverSettings
if readable.contains(.tuningStep) {
    let hz = try await rig.receiverSetting(.tuningStep)
}
try await rig.setReceiverSetting(.ctcssTone, value: 885) // 88.5 Hz
try await rig.setRepeaterShift(.minus)
try await rig.setReceiverSetting(.repeaterOffset, value: 600_000)
```

| Setting | Units | rigctld set/get |
| --- | --- | --- |
| tuningStep | Hz; zero means automatic only on explicitly mapped models | N/n, set_ts/get_ts |
| repeaterShift | Typed minus/simplex/plus; integer -1/0/1 in the generic API | R/r, set_rptr_shift/get_rptr_shift; wire tokens `-`, `None`, `+` |
| repeaterOffset | Nonnegative Hz magnitude | O/o, set_rptr_offs/get_rptr_offs |
| ctcssTone | Tenths of Hz | C/c, set_ctcss_tone/get_ctcss_tone |
| ctcssSquelch | Tenths of Hz | set_ctcss_sql/get_ctcss_sql |
| dcsCode | Decimal digits of the displayed code: 23 means 023 | D/d, set_dcs_code/get_dcs_code |
| dcsSquelch | Decimal code digits | set_dcs_sql/get_dcs_sql |

Both short and long setting commands retain explicit VFOA/VFOB/Main/Sub tokens. An unqualified bridge request uses A. Unsupported receiver targeting fails rather than silently writing the other receiver. The existing bridge's broader current-VFO tracking remains P16 work.

Getters emit the value without a default-protocol RPRT trailer. Extended responses contain the command, Hamlib's field label, and RPRT status. Setters emit RPRT status. `dump_caps` reports per-setting directions and DCD availability. Existing memory/channel commands remain outside this feature.

## Model-specific behavior

- **Icom/Xiegu:** exact per-model CI-V step tables, read/write registrations, offset field widths and allowed tone/code lists. Queries validate command identity, field width, BCD and allowed values. Offsets require exact 100 Hz units. DCS values exclude polarity on read; setting a code uses normal TX/RX polarity, matching Hamlib. The scalar API does not expose polarity selection. Tone values preserve enable state.
- **Kenwood HF/compatible:** EX057 or TN/CN commands with exact index bases. Getters use IF, TN or CN as registered for each model. TS-990 main/sub qualifiers are retained. Setters use the existing bounded ID verification and rejection handling.
- **Kenwood handheld/mobile:** TH-D72, TH-D74/75 and TM records have separate schemas. Writes validate input before I/O, read the requested band, preserve unrelated fields, mutate the intended fields, and validate the write echo under one CAT transaction. TH-D74/75 fine-step changes preserve the coarse RX/TX step fields. Zero handheld tones disable their function; TM CTCSS values preserve enable flags, while TM DCS SQL follows its backend's enable/disable semantics.
- **Yaesu newcat:** model-specific targetability, tone widths, fast/slow steps, and band-dependent offset menus. FT-991/991A use their dedicated CT/CN state semantics. FTX-1 uses EX0306 tuning menus and its own band-specific offset units and bounds. FTX-1 value writes escape memory mode and preserve CT state. FT-710/FTDX-10 use documented EX0305 mode-specific menus rather than the unavailable generic FS command. Exact advertised values are required instead of Hamlib's silent rounding.
- **Yaesu portable binary:** settings are write-only. Tone/code values populate both packed BCD fields; each write drains its ACK. FT-817/818 store a DCS TX value without enabling an encoder; FT-857/897 variants have a separate DCS encoder command.
- **FT-847:** a manufacturer-documented 39-tone CAT-code table, satellite tone routing, binary repeater opcodes and offset encoding. Sets do not await nonexistent ACKs. UNI links do not advertise offset writes or DCD.
- **FT-100:** tone and DCS indices and repeater flags use its 32-byte status record. The manufacturer's tone table replaces the duplicated legacy backend entries.
- **Ten-Tec:** Orion/Orion II use receiver-specific RMI/RSI tuning commands. B is rejected as ambiguous; A/Main and Sub are explicit. Pegasus's increment is local software state, initially 100 Hz, exactly as Hamlib TT-550 implements it; this does not imply a front-panel CAT setting or complete VFO-operation support.

`SupportsDCD` now has per-model/link availability. Mappings cover CI-V 15 01, Kenwood/Elecraft BY layouts, handheld/mobile BY band replies, portable/FT-847 RX-status bit 7 and FTX-1 RI P8. The FTX-1's dedicated implementation is distinct from the unsupported shared newcat DCD stub. The [catalog snapshot](RECEIVER_SETTINGS_CATALOG_2026-11-30.json) records every current entry's declarations. A shared protocol conformance alone is not a capability claim.

## Identity corrections and manufacturer evidence

- Original ID-52A/E defaults to **A6**; PLUS remains **B4**. Command sets, enum defaults and factories are separated. The original's DCD, duplex, offset and value commands are independently checked against its [CI-V guide](https://www.icomjapan.com/support/manual/3413/) and the 50-tone/104-DTCS lists in its [Advanced manual](https://www.icomjapan.com/support/manual/3412/). Hamlib model 3093 remains a **comparison proxy for PLUS**, not an identity match for the original. Receiver targeting and other model capabilities still have separate audits.
- Orion II is **TT-566**, per [Ten-Tec's 566 manual](https://www.tentec.com/wp-content/uploads/2016/05/566_manual_release4_1006.pdf). The catalog label is corrected. `TenTecModel.orionII` retains its previous raw string for persisted/source compatibility.
- [FT-991A CAT reference 1711-D](https://www.yaesu.com/Files/4CB893D7-1018-01AF-FA97E9E9AD48B50C/FT-991A_CAT_OM_ENG_1711-D.pdf) requires both CN selector fields before the tone index. Swift deliberately corrects the short CN format in Hamlib's SQL setter.
- [FT-100 Operating Manual](https://bitsavers.trailing-edge.com/communications/yaesu/ft-100/Yaesu_FT-100_Operating_Manual_1998.pdf), pp.51/99, supplies the original 39-tone table. Hamlib repeats 173.8/179.9, shifting later indices. Boundary tests cover the manufacturer's final index 38 = 250.3 Hz.
- [FT-847 Operating Manual](https://yaesu.com/Files/4CB893D7-1018-01AF-FA97E9E9AD48B50C/FT-847_Opr%20Man.pdf), p.93, supplies 39 frequency-to-CAT-code pairs. The backend inserts an extra 206.5 Hz into that 39-code table. Swift excludes that unsupported tone and tests 210.7 Hz and 250.3 Hz explicitly.
- [FT-710 CAT reference 2306-C](https://www.yaesu.com/Files/4CB893D7-1018-01AF-FA97E9E9AD48B50C/FT-710_CAT_OM_ENG_2306-C.pdf) and [FTDX10 CAT reference 2308-F](https://www.yaesu.com/Files/4CB893D7-1018-01AF-FA97E9E9AD48B50C/FTDX10_CAT_OM_ENG_2308-F.pdf), MENU chart 03/05, define their actual step menus. These mappings exceed the Hamlib generic FS implementation.

## Remaining declared-hook exceptions

These are explicit exceptions to the baseline hook inventory, not silently counted as completed features:

| Model | Direction | Reason / next action |
| --- | --- | --- |
| IC-718 | get_ts | Wire code 01 maps to 1/5/9 kHz in the Hamlib table. The [manufacturer manual](https://www.icomeurope.com/wp-content/uploads/2019/07/IC-718_ENG_IM_11.pdf), pp.18–19/58, describes front-panel steps and lists `10` as Set TS, but provides no Hz-to-code mapping or read command. Getter remains unresolved/unavailable; writes retain the registered backend table and its evidence limitation. |
| IC-7200 | CTCSS tone/SQL set/get | Reviewed [Advanced Instructions](https://www.icomjapan.com/support/manual/1507/), pp.11-3–11-5: complete CI-V table omits `1B` tone commands and FM. Classified as documented unavailable for this implementation, despite generic Hamlib hooks with a null tone list. Read/write no-I/O regressions prevent accidental inheritance. |
| IC-F8101 | set_ts/get_ts | Reviewed [CI-V Information, firmware 4.08 or later](https://www.icomjapan.com/support/manual/1586/), pp.2–5: no tuning-step command is listed. Classified as documented unavailable for that guide/firmware scope; Hamlib's generic hooks have no private step table. No-I/O regressions cover both directions. Earlier firmware remains unverified. |
| FT-847UNI | set_rptr_offs/get_dcd | Hamlib backend explicitly returns unimplemented on unidirectional links. Availability remains false; bidirectional FT-847 has the mapped paths. |

## Validation and execution plan

- Final Swift suite: **1,491 tests in 114 suites pass**; hardware suites skip without configured devices. Seven offline audit regressions and the public-documentation check pass.
- The differential run against Hamlib 49d0aeb covers **68 cases across 11 model/family representatives**: 67 agree on the setting/value behavior, including explicitly named query, VFO-selection and memory-escape differences. One case remains a **reference rejection**, FT-847 `R +`: the backend's private command table marks the valid shift opcode incomplete and returns invalid parameter before I/O. Swift emits the documented `00 00 00 00 49`; this is wire-tested against the manufacturer table, not counted as a Hamlib match or hardware test.
- Swift wire tests exercise units, model-specific fields, receiver targeting, malformed responses, unsupported/no-write paths, and rejection. A concurrent DCD request cannot interrupt a packed setting transaction; successful and rejected updates release ownership.
- [Differential results](HAMLIB_RECEIVER_DIFF_2026-11-30.json) retain raw reference/Swift frames, values and errors. The explicit fixtures test software behavior, not RF behavior. VFO-selection and memory-escape differences are named separately from exact matches. A reference error remains visible and is not converted into a pass.
- Reproduce with a current upstream Hamlib build and a freshly built HamlibDiffClient:

```sh
HAMLIB_BUILD="$PWD/.build/HamlibParityReference" python3 Scripts/hamlib-receiver-diff.py --json /tmp/receiver-diff.json
Tools/SwiftRigControlTools/.build/debug/HamlibDiffClient --list --receiver-settings
python3 Scripts/test_hamlib_coverage.py
```

The earlier [catalog/path audit](HAMLIB_COVERAGE_2026-11-30.md) remains an immutable `ec027bb` baseline. Its totals do not describe these later additions. The coverage runner now probes the newly bridged setting directions, rather than classifying them as missing bridge commands.

Next execution order:

1. IC-7200 tone and IC-F8101 step exceptions have been checked against their manufacturer command tables and remain unavailable. Resolve the remaining IC-718 Hz-to-code/read evidence gap without inventing a mapping. [The follow-up AGC audit](ICOM_AGC_PARITY_2026-11-30.md) also closes IC-905/IC-9100 P06 mappings.
2. Broaden differential cases from representative families to every declared model/direction, including rejection and optional hardware/firmware restrictions; retain meaningful query/verification differences.
3. Continue P04–P07 correctness audits, then P12 memory/channel layouts, P13 DSP/secondary levels, P14 parameters/control and P15 metering/keyer gaps from the baseline.
4. Finish P16 bridge semantics, particularly current-VFO tracking and requested transmit VFOs; test P17 transport variants and native SmartSDR separately.
5. Run P20 hardware validation and retain unverified model status until field results exist. Continue P21 new-radio intake against upstream registrations and manufacturer CAT manuals.

This ordering is part of the [catalog-wide execution plan](PARITY_EXECUTION_PLAN.md); finishing these common APIs does not close the larger parity backlog.
