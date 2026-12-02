# Catalog and operation parity refresh — 2026-11-30

Reference: [Hamlib 49d0aeb](https://github.com/Hamlib/Hamlib/commit/49d0aeb3d6c6f2dd78623f973e057869ee8fa374), freshly cloned and built for this audit. `rigctl --version` reports `rigctl Hamlib 5.0.0~git 2026-11-28T04:40:08Z SHA=49d0aeb 64-bit`. The library/client under test is SwiftRigControl `ec027bb`; the audit client was rebuilt before probing. The older installed reference was `91e7b97` and was not used for these results.

The complete catalog has **137 entries**: **129 serial entries probed**, **8 native SmartSDR TCP slices mapped but not probed**. Serial connection failures: **0**. This is a declared-capability/path audit, not a wire-correctness or hardware-parity score.

## Evidence and limits

- Subsequent receiver-setting and DCD implementation is documented in the [receiver-setting report](RECEIVER_SETTINGS_PARITY_2026-11-30.md), [current declaration inventory](RECEIVER_SETTINGS_CATALOG_2026-11-30.json) and [differential evidence](HAMLIB_RECEIVER_DIFF_2026-11-30.json). Original ID-52 defaults and the Orion II name have since been corrected. The baseline numbers below are preserved.
- This snapshot measures library revision `ec027bb`, before the DCD common API/bridge addition. Its operation counts and JSON remain a baseline, not a claim about later implementation state. A subsequent targeted TH-D75 run reports `get_dcd` as `yes` (accepted with I/O); the new API is wire-tested for TH-D72-family band status, with hardware confirmation pending.
- [Catalog mapping and declared operation plans](HAMLIB_CATALOG_2026-11-30.json) retain every entry, protocol, Hamlib model/backend, uncertainty note and TCP exclusion.
- [Serial operation outcomes](HAMLIB_OPERATIONS_2026-11-30.json) retain each tested command category, operation, verdict and error. Read and write directions are independent.
- `yes`: command accepted with wire I/O; `attempt`: wire I/O occurred but the operation failed; `local`: accepted without wire I/O; `no`: unsupported/invalid or failed before I/O; `bridge`: the planned operation has no implemented bridge command.
- The fake radios are permissive ACK/echo endpoints. They cannot validate bytes, device rejection, read values, tuning limits, firmware restrictions or hardware options. Binary status getters and packed-record edits often fail because the generic fake has no real status payload. Such attempts are evidence of a path, not working parity.
- Scope/spectrum-related items are excluded from the counts below but retained in the JSON. The tool covers its enumerated core commands, modes, levels, functions, VFO/scan operations and standard parameters; it is not an exhaustive enumeration of every Hamlib API.
- Swift API availability, individual wire fixtures, transport variants and hardware verification remain separate evidence dimensions. SmartSDR declarations are inventoried, not serial-probed. No hardware was exercised.

## Outcomes, excluding scope

| Outcome | Operation-directions |
| --- | ---: |
| yes | 4388 |
| attempt | 2856 |
| local | 96 |
| no | 1887 |
| bridge | 1410 |

## By protocol

| Protocol | Radios | yes | attempt | local | no | bridge |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| ElecraftProtocol | 6 | 219 | 204 | 6 | 25 | 10 |
| HamgeekUSDXProtocol | 1 | 10 | 2 | 2 | 1 | 0 |
| IcomCIVProtocol | 55 | 2419 | 1000 | 6 | 672 | 785 |
| KenwoodProtocol | 22 | 671 | 619 | 22 | 251 | 117 |
| QRPLabsQMXProtocol | 1 | 7 | 8 | 1 | 4 | 0 |
| THD72Protocol | 4 | 32 | 32 | 4 | 65 | 75 |
| THFamilyCAT | 2 | 16 | 4 | 4 | 46 | 22 |
| TMFamilyCAT | 2 | 2 | 12 | 4 | 48 | 46 |
| TenTecLegacyProtocol | 3 | 21 | 0 | 8 | 85 | 2 |
| TenTecOrionProtocol | 3 | 35 | 23 | 6 | 120 | 16 |
| YaesuCATProtocol | 16 | 852 | 771 | 15 | 342 | 271 |
| YaesuFT1000MPCAT | 4 | 58 | 50 | 4 | 90 | 0 |
| YaesuFT100CAT | 1 | 13 | 5 | 1 | 11 | 6 |
| YaesuFT847CAT | 3 | 33 | 16 | 3 | 17 | 18 |
| YaesuPortableCAT | 6 | 0 | 110 | 10 | 110 | 42 |

## Largest reported gaps

Counts are affected catalog entries, including aliases and variants. They are not distinct physical radios. `no` needs investigation: capability restrictions, chosen test values and fake-radio limitations can all cause it.

| Category | Operation | Affected entries | no | bridge |
| --- | --- | ---: | ---: | ---: |
| core | set_mem | 86 | 0 | 86 |
| core | get_dcd | 85 | 0 | 85 |
| core | set_channel | 81 | 0 | 81 |
| core_get | get_channel | 81 | 0 | 81 |
| core | set_ctcss_tone | 78 | 0 | 78 |
| core | set_ctcss_sql | 73 | 0 | 73 |
| core_get | get_ctcss_tone | 69 | 0 | 69 |
| core | set_ts | 65 | 0 | 65 |
| core_get | get_ctcss_sql | 64 | 0 | 64 |
| core | set_rptr_shift | 63 | 0 | 63 |
| core | set_rptr_offs | 59 | 0 | 59 |
| level | VOXDELAY | 56 | 56 | 0 |
| level_get | VOXDELAY | 56 | 56 | 0 |
| core_get | get_ts | 52 | 0 | 52 |
| core_get | get_split_mode | 51 | 51 | 0 |
| core | set_split_mode | 50 | 50 | 0 |
| core_get | get_rptr_offs | 50 | 0 | 50 |
| core_get | get_mem | 42 | 0 | 42 |
| core_get | get_rptr_shift | 42 | 0 | 42 |
| level | BKINDL | 42 | 42 | 0 |
| level_get | BKINDL | 42 | 42 | 0 |
| core_get | get_ant | 41 | 41 | 0 |
| core | set_ant | 39 | 39 | 0 |
| level | ANTIVOX | 38 | 38 | 0 |
| level_get | ANTIVOX | 38 | 38 | 0 |
| param_get | BACKLIGHT | 32 | 0 | 32 |
| param_set | BACKLIGHT | 32 | 0 | 32 |
| level | BAND_SELECT | 30 | 30 | 0 |
| level | PBT_IN | 29 | 29 | 0 |
| level | PBT_OUT | 29 | 29 | 0 |

## Mapping exceptions

- **Original ID-52:** model 3093 is Hamlib’s ID-52A/E PLUS backend. The original model remains a proxy mapping; this does not establish identical command support. Review the original/PLUS manufacturer manuals before closing P01.
- **Orion II label:** the current catalog says TT-599, while Hamlib model 16008 identifies TT-565/566 Orion I/II. Correct the identity with compatibility for existing catalog names after reviewing official model documentation. This audit retains the existing catalog name.
- Other shared/regional/optional-power mappings are recorded against a backend, not certified as exact firmware or hardware matches. P01 therefore remains partial.

## Next implementation order

1. Resolve the two flagged identity/proxy mappings and review shared variants without automatically copying capability masks.
2. Add DCD/squelch-status as a vertical slice through a common trait/controller and rigctld. Start with the existing TH-D72-family busy-status implementation; verify exact status semantics per model before extending other engines.
3. Audit unsupported read/write level and function directions against current upstream source, prioritizing VOX delay, break-in delay, anti-VOX and PBT. Keep the eight undocumented Icom/Xiegu AGC tables blocked on evidence.
4. Add tuning-step, repeater shift/offset and CTCSS/DCS value APIs and bridge commands with per-model tables, then memory/channel operations after their packed layouts are validated.
5. Run simulator differential checks and replace attempted/mock-only results with exact wire evidence. Build a native TCP harness for all eight SmartSDR slices and retain hardware as a separate validation column.

## Reproduction and validation

Build current upstream Hamlib and the tools client first. With `HAMLIB_BUILD` set to that build directory:

```sh
python3 Scripts/test_hamlib_coverage.py
python3 Scripts/hamlib-coverage.py --inventory-json Documentation/HAMLIB_CATALOG_2026-11-30.json
python3 Scripts/hamlib-coverage.py --jobs 24 --directions --json Documentation/HAMLIB_OPERATIONS_2026-11-30.json --markdown /tmp/parity-table.md
```

Six offline regressions pass for directional planning, getter retention, local-versus-wire outcomes, invalid capability dumps, mapping caveats and Markdown columns. CI now runs them. The rebuilt client completed the 129-entry direction-aware run. The library itself was unchanged in this slice; its preceding full result remains 1,429 Swift tests in 106 suites, with hardware suites skipped.

## Complete catalog mapping

| Catalog entry | Protocol | Hamlib model | Hamlib name | Measurement |
| --- | --- | ---: | --- | --- |
| Icom IC ID-1 | IcomCIVProtocol | 3054 | IC ID-1 | Serial probe |
| Icom IC-2730 | IcomCIVProtocol | 3072 | IC-2730 | Serial probe |
| Icom IC-7000 | IcomCIVProtocol | 3060 | IC-7000 | Serial probe |
| Icom IC-703 | IcomCIVProtocol | 3055 | IC-703 | Serial probe |
| Icom IC-705 | IcomCIVProtocol | 3085 | IC-705 | Serial probe |
| Icom IC-706 | IcomCIVProtocol | 3009 | IC-706 | Serial probe |
| Icom IC-706MKII | IcomCIVProtocol | 3010 | IC-706MkII | Serial probe |
| Icom IC-706MKIIG | IcomCIVProtocol | 3011 | IC-706MkIIG | Serial probe |
| Icom IC-7100 | IcomCIVProtocol | 3070 | IC-7100 | Serial probe |
| Icom IC-718 | IcomCIVProtocol | 3013 | IC-718 | Serial probe |
| Icom IC-7200 | IcomCIVProtocol | 3061 | IC-7200 | Serial probe |
| Icom IC-7300 | IcomCIVProtocol | 3073 | IC-7300 | Serial probe |
| Icom IC-7300MK2 | IcomCIVProtocol | 3094 | IC-7300MK2 | Serial probe |
| Icom IC-735 | IcomCIVProtocol | 3019 | IC-735 | Serial probe |
| Icom IC-7400 | IcomCIVProtocol | 3046 | IC-746PRO | Serial probe |
| Icom IC-7410 | IcomCIVProtocol | 3067 | IC-7410 | Serial probe |
| Icom IC-746 | IcomCIVProtocol | 3023 | IC-746 | Serial probe |
| Icom IC-746PRO | IcomCIVProtocol | 3046 | IC-746PRO | Serial probe |
| Icom IC-751 | IcomCIVProtocol | 3024 | IC-751 | Serial probe |
| Icom IC-756 | IcomCIVProtocol | 3026 | IC-756 | Serial probe |
| Icom IC-756PRO | IcomCIVProtocol | 3027 | IC-756PRO | Serial probe |
| Icom IC-756PROII | IcomCIVProtocol | 3047 | IC-756PROII | Serial probe |
| Icom IC-756PROIII | IcomCIVProtocol | 3057 | IC-756PROIII | Serial probe |
| Icom IC-7600 | IcomCIVProtocol | 3063 | IC-7600 | Serial probe |
| Icom IC-7610 | IcomCIVProtocol | 3078 | IC-7610 | Serial probe |
| Icom IC-7700 | IcomCIVProtocol | 3062 | IC-7700 | Serial probe |
| Icom IC-7760 | IcomCIVProtocol | 3092 | IC-7760 | Serial probe |
| Icom IC-7800 | IcomCIVProtocol | 3056 | IC-7800 | Serial probe |
| Icom IC-7850 | IcomCIVProtocol | 3075 | IC-7850/7851 | Serial probe |
| Icom IC-7851 | IcomCIVProtocol | 3075 | IC-7850/7851 | Serial probe |
| Icom IC-820H | IcomCIVProtocol | 3032 | IC-820H | Serial probe |
| Icom IC-905 | IcomCIVProtocol | 3090 | IC-905 | Serial probe |
| Icom IC-9100 | IcomCIVProtocol | 3068 | IC-9100 | Serial probe |
| Icom IC-910H | IcomCIVProtocol | 3044 | IC-910 | Serial probe |
| Icom IC-92D | IcomCIVProtocol | 3065 | IC-92D | Serial probe |
| Icom IC-970 | IcomCIVProtocol | 3035 | IC-970 | Serial probe |
| Icom IC-9700 | IcomCIVProtocol | 3081 | IC-9700 | Serial probe |
| Icom IC-F8101 | IcomCIVProtocol | 3086 | IC-F8101 | Serial probe |
| Icom IC-R20 | IcomCIVProtocol | 3058 | IC-R20 | Serial probe |
| Icom IC-R30 | IcomCIVProtocol | 3080 | IC-R30 | Serial probe |
| Icom IC-R6 | IcomCIVProtocol | 3077 | IC-R6 | Serial probe |
| Icom IC-R7100 | IcomCIVProtocol | 3041 | IC-R7100 | Serial probe |
| Icom IC-R75 | IcomCIVProtocol | 3039 | IC-R75 | Serial probe |
| Icom IC-R8600 | IcomCIVProtocol | 3079 | IC-R8600 | Serial probe |
| Icom IC-R9500 | IcomCIVProtocol | 3066 | IC-R9500 | Serial probe |
| Icom IC-RX7 | IcomCIVProtocol | 3069 | IC-RX7 | Serial probe |
| Icom ID-31 | IcomCIVProtocol | 3083 | ID-31 | Serial probe |
| Icom ID-4100 | IcomCIVProtocol | 3082 | ID-4100 | Serial probe |
| Icom ID-51 | IcomCIVProtocol | 3084 | ID-51 | Serial probe |
| Icom ID-5100 | IcomCIVProtocol | 3071 | ID-5100 | Serial probe |
| Icom ID-52 | IcomCIVProtocol | 3093 | ID-52A/E PLUS | Serial probe; mapping review needed |
| Icom ID-52 PLUS | IcomCIVProtocol | 3093 | ID-52A/E PLUS | Serial probe |
| Yaesu FT-100 | YaesuFT100CAT | 1021 | FT-100 | Serial probe |
| Yaesu FT-1000MP | YaesuFT1000MPCAT | 1024 | FT-1000MP | Serial probe |
| Yaesu FT-1000MP MARK-V | YaesuFT1000MPCAT | 1004 | FT-1000MP MARK-V | Serial probe |
| Yaesu FT-1000MP MARK-V Field | YaesuFT1000MPCAT | 1025 | FT-1000MP MARK-V Field | Serial probe |
| Yaesu FT-2000 | YaesuCATProtocol | 1029 | FT-2000 | Serial probe |
| Yaesu FT-450 | YaesuCATProtocol | 1027 | FT-450 | Serial probe |
| Yaesu FT-450D | YaesuCATProtocol | 1046 | FT-450D | Serial probe |
| Yaesu FT-710 | YaesuCATProtocol | 1049 | FT-710 | Serial probe |
| Yaesu FT-817 | YaesuPortableCAT | 1020 | FT-817 | Serial probe |
| Yaesu FT-818 | YaesuPortableCAT | 1041 | FT-818 | Serial probe |
| Yaesu FT-847 | YaesuFT847CAT | 1001 | FT-847 | Serial probe |
| Yaesu FT-847UNI | YaesuFT847CAT | 1038 | FT-847UNI | Serial probe |
| Yaesu FT-857 | YaesuPortableCAT | 1022 | FT-857 | Serial probe |
| Yaesu FT-857D | YaesuPortableCAT | 1022 | FT-857 | Serial probe |
| Yaesu FT-891 | YaesuCATProtocol | 1036 | FT-891 | Serial probe |
| Yaesu FT-897 | YaesuPortableCAT | 1023 | FT-897 | Serial probe |
| Yaesu FT-897D | YaesuPortableCAT | 1043 | FT-897D | Serial probe |
| Yaesu FT-920 | YaesuFT1000MPCAT | 1014 | FT-920 | Serial probe |
| Yaesu FT-950 | YaesuCATProtocol | 1028 | FT-950 | Serial probe |
| Yaesu FT-991 | YaesuCATProtocol | 1035 | FT-991 | Serial probe |
| Yaesu FT-991A | YaesuCATProtocol | 1035 | FT-991 | Serial probe |
| Yaesu FTDX-10 | YaesuCATProtocol | 1042 | FTDX-10 | Serial probe |
| Yaesu FTDX-101D | YaesuCATProtocol | 1040 | FTDX-101D | Serial probe |
| Yaesu FTDX-101MP | YaesuCATProtocol | 1044 | FTDX-101MP | Serial probe |
| Yaesu FTDX-1200 | YaesuCATProtocol | 1034 | FTDX-1200 | Serial probe |
| Yaesu FTDX-3000 | YaesuCATProtocol | 1037 | FTDX-3000 | Serial probe |
| Yaesu FTDX-5000 | YaesuCATProtocol | 1032 | FTDX-5000 | Serial probe |
| Yaesu FTDX-9000 | YaesuCATProtocol | 1030 | FTDX-9000 | Serial probe |
| Yaesu FTX-1 | YaesuCATProtocol | 1051 | FTX-1 | Serial probe |
| Yaesu mcHF QRP | YaesuFT847CAT | 1045 | mcHF QRP | Serial probe |
| Kenwood TH-D72 | THD72Protocol | 2033 | TH-D72A | Serial probe |
| Kenwood TH-D72A | THD72Protocol | 2033 | TH-D72A | Serial probe |
| Kenwood TH-D74 | THD72Protocol | 2042 | TH-D74 | Serial probe |
| Kenwood TH-D75 | THD72Protocol | 2059 | TH-D75 | Serial probe |
| Kenwood TH-F6A | THFamilyCAT | 2019 | TH-F6A | Serial probe |
| Kenwood TH-F7E | THFamilyCAT | 2020 | TH-F7E | Serial probe |
| Kenwood TM-D710(G) | TMFamilyCAT | 2034 | TM-D710(G) | Serial probe |
| Kenwood TM-V71(A) | TMFamilyCAT | 2035 | TM-V71(A) | Serial probe |
| Kenwood TS-2000 | KenwoodProtocol | 2014 | TS-2000 | Serial probe |
| Kenwood TS-450S | KenwoodProtocol | 2003 | TS-450S | Serial probe |
| Kenwood TS-480HX | KenwoodProtocol | 2028 | TS-480 | Serial probe |
| Kenwood TS-480SAT | KenwoodProtocol | 2028 | TS-480 | Serial probe |
| Kenwood TS-570D | KenwoodProtocol | 2004 | TS-570D | Serial probe |
| Kenwood TS-570S | KenwoodProtocol | 2016 | TS-570S | Serial probe |
| Kenwood TS-590S | KenwoodProtocol | 2031 | TS-590S | Serial probe |
| Kenwood TS-590SG | KenwoodProtocol | 2037 | TS-590SG | Serial probe |
| Kenwood TS-690S | KenwoodProtocol | 2005 | TS-690S | Serial probe |
| Kenwood TS-850S | KenwoodProtocol | 2009 | TS-850 | Serial probe |
| Kenwood TS-870S | KenwoodProtocol | 2010 | TS-870S | Serial probe |
| Kenwood TS-890S | KenwoodProtocol | 2041 | TS-890S | Serial probe |
| Kenwood TS-940S | KenwoodProtocol | 2011 | TS-940S | Serial probe |
| Kenwood TS-950S | KenwoodProtocol | 2012 | TS-950S | Serial probe |
| Kenwood TS-950SDX | KenwoodProtocol | 2013 | TS-950SDX | Serial probe |
| Kenwood TS-990S | KenwoodProtocol | 2039 | TS-990S | Serial probe |
| Elecraft K2 | ElecraftProtocol | 2021 | K2 | Serial probe |
| Elecraft K3 | ElecraftProtocol | 2029 | K3 | Serial probe |
| Elecraft K3S | ElecraftProtocol | 2043 | K3S | Serial probe |
| Elecraft K4 | ElecraftProtocol | 2047 | K4 | Serial probe |
| Elecraft KX2 | ElecraftProtocol | 2044 | KX2 | Serial probe |
| Elecraft KX3 | ElecraftProtocol | 2045 | KX3 | Serial probe |
| Xiegu G90 | IcomCIVProtocol | 3088 | G90 | Serial probe |
| Xiegu X6100 | IcomCIVProtocol | 3087 | X6100 | Serial probe |
| Xiegu X6200 | IcomCIVProtocol | 3091 | X6200 | Serial probe |
| FlexRadio 6000-series | KenwoodProtocol | 2036 | 6xxx | Serial probe |
| FlexRadio PiHPSDR | KenwoodProtocol | 2040 | PiHPSDR | Serial probe |
| FlexRadio PowerSDR | KenwoodProtocol | 2048 | PowerSDR | Serial probe |
| FlexRadio SDR-Console | KenwoodProtocol | 2056 | SDRConsole | Serial probe |
| FlexRadio SmartSDR Slice A | FlexSmartSDRProtocol | 23005 | SmartSDR Slice A | Not probed (TCP) |
| FlexRadio SmartSDR Slice B | FlexSmartSDRProtocol | 23006 | SmartSDR Slice B | Not probed (TCP) |
| FlexRadio SmartSDR Slice C | FlexSmartSDRProtocol | 23007 | SmartSDR Slice C | Not probed (TCP) |
| FlexRadio SmartSDR Slice D | FlexSmartSDRProtocol | 23008 | SmartSDR Slice D | Not probed (TCP) |
| FlexRadio SmartSDR Slice E | FlexSmartSDRProtocol | 23009 | SmartSDR Slice E | Not probed (TCP) |
| FlexRadio SmartSDR Slice F | FlexSmartSDRProtocol | 23010 | SmartSDR Slice F | Not probed (TCP) |
| FlexRadio SmartSDR Slice G | FlexSmartSDRProtocol | 23011 | SmartSDR Slice G | Not probed (TCP) |
| FlexRadio SmartSDR Slice H | FlexSmartSDRProtocol | 23012 | SmartSDR Slice H | Not probed (TCP) |
| FlexRadio Thetis | KenwoodProtocol | 2054 | Thetis | Serial probe |
| Ten-Tec Eagle | TenTecOrionProtocol | 16013 | TT-599 Eagle | Serial probe |
| Ten-Tec Jupiter (TT-538) | TenTecLegacyProtocol | 16002 | TT-538 Jupiter | Serial probe |
| Ten-Tec Orion (TT-565) | TenTecOrionProtocol | 16008 | TT-565/566 Orion I/II | Serial probe |
| Ten-Tec Orion II (TT-599) | TenTecOrionProtocol | 16008 | TT-565/566 Orion I/II | Serial probe; mapping review needed |
| Ten-Tec Pegasus (TT-550) | TenTecLegacyProtocol | 16001 | TT-550 | Serial probe |
| Ten-Tec RX-320 | TenTecLegacyProtocol | 16003 | RX-320 | Serial probe |
| Lab599 TX-500 | KenwoodProtocol | 2050 | TX-500 | Serial probe |
| QRP Labs QMX | QRPLabsQMXProtocol | 2057 | QMX | Serial probe |
| Hamgeek uSDX | HamgeekUSDXProtocol | 2058 | uSDX | Serial probe |
