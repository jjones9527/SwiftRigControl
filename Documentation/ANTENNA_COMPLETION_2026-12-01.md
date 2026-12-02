# Antenna implementation and catalog audit — 2026-12-01

The current catalog's antenna command paths have been audited against
Hamlib `49d0aeb3d6c6f2dd78623f973e057869ee8fa374`. The
[137-entry declaration inventory](ANTENNA_CATALOG_2026-12-01.json) now has
49 entries advertising multiple selectable inputs and no unexplained
reference-hook gaps. This is software command coverage, not a hardware-parity
percentage. Two portable read-only paths and two fixed-port Elecraft paths
are accounted for separately. IC-7100 is an explicit manufacturer-based
exclusion despite the reference hook.

## Implemented and corrected

| Family | Result |
| --- | --- |
| Yaesu newcat | FT-2000/950, FTDX-1200/3000 and now FTDX-5000/9000/101D/101MP have explicit profiles. Main/A and Sub/B targeting is implemented only where the command tables define receiver digits. Current-receiver bridge calls query VS and retain ownership through AN/verification. |
| Yaesu RX routing | FT-2000/5000/9000 decode the independent RX flag and support requested RX-input state with a read-before-write and verified postcondition. AN5 is never resent after uncertain delivery. **Provisional:** enabling sends AN<r>5 per the FTDX-5000/9000 CAT tables; disabling re-sends the current TX choice on the assumption that it clears the RX flag, which no manufacturer table states. FT-2000 has no cited CAT table for this setter. A failed postcondition throws rather than leaving state unknown; hardware confirmation is required before calling it verified. FTDX-3000 retains its menu-032 decoder. FTDX-101 ANT3 reads its menu, returning unknown TX for conflicting firmware definitions. |
| Yaesu portables | FT-817/818 read band assignments and antenna bits through EEPROM reads only. Model-specific band mapping, byte parity and the current-VFO exception are explicit. Front=1, rear=2. Setters reject without writing EEPROM. Other portable models do not inherit these addresses. |
| Icom | IC-7400/7410/746/746PRO/756 and PRO variants, 7700/7760/7800/7850/7851/9100, R6/R75/R8600/R9500 now expose their registered antenna paths, alongside existing 7600/7610/R30 mappings. Option-bearing profiles preserve their RX option, validate the entire reply, and bound wire indices. IC-7850/7851 per-port option reads do not change selection. |
| Kenwood-derived | TX-500 and PiHPSDR now use their explicitly registered short AN forms. Existing TS-2000/480/570/590/870/890/990 forms remain. TS-2000's AN0 exception stays model-specific. |
| Kenwood handhelds | TH-F6A/F7E use CR-terminated ANT commands and native echoed setters, with two logical inputs and strict parsing. |
| Elecraft | K2/K3/K3S/K4 retain their mapped AN forms and optional-tuner restrictions. KX2/KX3 can query/select their single AN1 choice without advertising multi-port switching. |
| Ten-Tec | Orion/Orion II implement atomic KA read-modify-write for ANT1/2 and receiver-specific reads, including RX-only input 3. Peer receiver assignments are preserved, including ANT3. Eagle does not inherit this map. Separate TX routes remain unknown. |
| Flex CAT/native | Flex 6xxx/PowerSDR/Thetis had multi-antenna capability claims despite disabled reference CAT hooks and no implementation. Their software selector count is corrected to 1. PiHPSDR is independently mapped. Native SmartSDR slices have no antenna hooks in this reference and do not inherit CAT commands. |

The public `AntennaRouting` value separates selection from known TX/RX
routes. Unknown routes stay nil. `SupportsAntennaRouting` and controller
methods expose verified receiver targeting without broadening CATProtocol.
For example:

```swift
let route = try await rig.antennaRouting(vfo: .sub)
try await rig.selectAntenna(2, vfo: .sub)
// Explicitly mapped FT-2000/FTDX-5000/9000 only (provisional, see above):
try await rig.setReceiveAntenna(true, vfo: .main)
```

The rigctld parser retains antenna VFO arguments, rejects extra fields and
unmapped aliases, and the handler rejects unsupported targeting before I/O.
Existing unqualified command enum cases remain available; two new targeted
cases preserve source compatibility for construction. **Migration:** clients
with exhaustive switches over RigctldCommand must handle the new cases.
Antenna replies consistently use ANTn/ANT_UNKNOWN labels, including Icom
option replies and Elecraft's unknown separate routes. Icom's option-based
RX field follows Hamlib compatibility metadata; it is not a physical port map.

## Source evidence

- Manufacturer [FTDX-5000 CAT 1907-D](https://yaesu.com/Files/4CB893D7-1018-01AF-FA97E9E9AD48B50C/FTDX5000_CAT_OM_ENG_1907-D.pdf),
  [FTDX-9000 PEP CAT](https://yaesu.com/Files/4CB893D7-1018-01AF-FA97E9E9AD48B50C/FTDX9000_PEP9000_CAT_MANUAL_EH010H121.pdf),
  and [FTDX-101D/MP CAT 2308-L](https://www.yaesu.com/Files/4CB893D7-1018-01AF-FA97E9E9AD48B50C/FTDX101MP_D_CAT_OM_ENG_2308-L.pdf)
  define the AN receiver digit and antenna/flag fields. The
  [FTDX-101 operating guide](https://www.yaesu.com/Files/4CB893D7-1018-01AF-FA97E9E9AD48B50C/FTDX101MP_D_OM_ENG_EH068H215_2406R-US-1.pdf)
  and manufacturer addendum conflict with the CAT table's ANT3 menu labels.
  Only menu 0/TRX has an unambiguous TX3 mapping across these sources.
- Hamlib [newcat.c:3932–4095](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/yaesu/newcat.c#L3932)
  defines receiver-targeted AN and mirrors the selected antenna into RX/TX,
  ignoring the RX flag. Model caps explicitly register the new paths.
- [ft817.c:704 and 1242](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/yaesu/ft817.c#L1242)
  defines read-only EEPROM addresses 55/59/7A, byte selection and 817/818
  band differences. No EEPROM write implementation has been added.
- [icom.c:8668–8880](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/icom/icom.c#L8668)
  and per-model private caps define zero-based antenna bytes and RX options.
  The [IC-7700 manufacturer command table](https://icomuk.co.uk/files/icom/pdf/productmanual/ic-7700_eng_1a.pdf#page=191)
  and [IC-7800 command table](https://icomuk.co.uk/files/icom/PDF/productManual/IC-7800_ENG_15.pdf#page=198)
  define four choices and a binary RX option; these override the inconsistent
  private-cap count/length in Hamlib 49d0aeb. Swift accepts the documented reply,
  not an invented extra byte. IC-785x per-port options use 1A 05 03 05–08.
- [th.c:2503](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/th.c#L2503)
  defines ANT 0/1. [tx500.c:311](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/tx500.c#L311)
  and pihpsdr.c:296 register the short AN helpers.
- [orion.c:2212](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/tentec/orion.c#L2212)
  defines KA's M/S/B/N assignments. Unlike that setter, Swift preserves
  the peer's RX-only assignment instead of forcing ANT3=N.
- flex6xxx.c:1469/1623/1777 has commented-out antenna hooks; the native
  flexradio/smartsdr.c caps also have no antenna hooks.

## Validation

All **1,602 Swift tests in 132 suites pass without compiler warnings**.
Twenty-one new test functions cover model factories, receiver digits and aliases,
RX flags and postconditions, uncertain delivery, per-port option queries,
Orion peer preservation, portable EEPROM decoding, fixed-port reads, strict
parsing and queued transaction ownership. Public documentation checks, the
rebuilt parity client and offline antenna/split/coverage fixture tests pass.

[New differential evidence](YAESU_TARGETED_ANTENNA_DIFFERENTIAL_2026-12-01.json)
retains 20 complete cases: 14 MATCH, four MATCH-OTHER-QUERY and two VALUE-DIFF.
No traces are empty and neither endpoint reports errors. All eight explicit
receiver setters agree. The two RX-on read differences retain the decoded
RX5 instead of Hamlib's mirrored TX value. Four current-receiver reads have
matching values with extra Swift VS queries; startup/cache behavior differs.
ANT3 firmware ambiguity is unit-tested but not claimed as a measured match.

The earlier [Kenwood 17-case](KENWOOD_ANTENNA_PARITY_2026-11-30.md),
[FT-950/1200 eight-case](YAESU_ANTENNA_PARITY_2026-11-30.md),
[FT-2000 six-case](FT2000_ANTENNA_PARITY_2026-11-30.md) and
[FTDX-3000 12-case](FTDX3000_ANTENNA_PARITY_2026-11-30.md) reports remain
historical evidence, with intentional differences and reference failures
preserved. A declaration inventory is not a replacement for those measurements.

## Explicit limits and follow-up

No physical radios were exercised. Band restrictions, antenna menus, installed
tuners, optional hardware and firmware acceptance remain device-dependent.
Rejected commands propagate rather than silently succeeding. RX state control
verifies its postcondition and can fail on firmware that does not implement the
requested transition; it does not retry a potentially non-idempotent RX command.

FTDX-101 non-TRX ANT3 TX identity remains unknown until firmware-specific
command evidence or a device capture resolves the conflicting documentation.
Receiver targets without verified addressing/restoration reject explicitly;
the broader P16 receiver-restoration work is still open. This batch does not
claim catalog-wide split or general VFO parity. Orion RX-only input is readable
and preserved, but the generic transmit-selector API does not select ANT3.
IC-7100's band-assigned connectors remain excluded, following its manufacturer
command table despite the inherited Hamlib hook. There is no new radio or
hardware-verification claim.

The antenna declaration audit is reproducible with:

```sh
HAMLIB_BUILD="$PWD/.build/HamlibParityReference" python3 Scripts/hamlib-antenna-catalog.py \
  --json .build/antenna-catalog.json
python3 Scripts/test_hamlib_antenna_catalog.py
```

Build HamlibDiffClient first in `Tools/SwiftRigControlTools`. For the measured
new Yaesu slice, run `Scripts/hamlib-yaesu-antenna-diff.py` with --radio filters
for FTDX-5000/9000/101D/101MP. Future catalog additions should rerun the inventory,
then supply model-specific fixtures; a hook or capability flag alone is not
completed radio support.
