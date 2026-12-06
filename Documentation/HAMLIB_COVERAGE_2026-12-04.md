# Hamlib operation coverage — 2026-12-04

Re-measured after the milestone 3 handheld, FTX-1, CSQL and Orion work.
The reference is the local Hamlib build at `49d0aeb`, and the outcomes are
command-path observations against permissive fake radios, not hardware
verification or a percentage of working features. The raw results are in
[HAMLIB_OPERATIONS_2026-12-04.json](HAMLIB_OPERATIONS_2026-12-04.json).
As in the December 3 report, scope-related items, USB audio and transceive
are excluded from the totals.

| Outcome | December 3 | December 4 | Change |
| --- | ---: | ---: | ---: |
| yes | 4864 | 4932 | +68 |
| attempt | 4001 | 4078 | +77 |
| local | 57 | 57 | 0 |
| no | 1092 | 947 | -145 |
| bridge | 623 | 623 | 0 |

No previously `yes` or `attempt` level/function path became `no` or
`bridge` in this measurement. This does not establish that each new wire
format is correct: the getter fake generally cannot return actual status.
CSQL and APF no longer have refused rows in this serial sample.

The remaining level/function work is not exhausted. For example, VOXDELAY
still has refused paths for TH-F6A/F7E (Hamlib itself returns ENIMPL),
PiHPSDR (read-only), Pegasus and X6100/X6200; the TS-990S and TX-500
midpoint writes are also refused. Hamlib declares BAND_SELECT for the
FT-100, FT-1000MP, FT-817/818, FT-857/897 and FT-920, but the first,
FT-920 and most binary backends register no setter; the FT-857 setter has
no BAND_SELECT case. FT-920 also has no level getter. Newcat BAND_SELECT
getters are not implemented by Hamlib. Other rows include ARO, DSQL, AIP,
BC2 and model-specific controls.
Subsequently, ARO was implemented for TH-D72/TH-D72A (menu item 18),
TH-F6A/F7E (`ARO`) and TM-D710/V71 (menu field P23), with source-derived
wire fixtures. The Icom and Xiegu ARO claims remain unimplemented: the
`icom_set_func` and `icom_get_func` switches at `49d0aeb` have no ARO case.
TH-D72/TH-D72A and TM-D710/V71 AIP has also been implemented and checked
with source-derived wire fixtures; the TH-D72 uses the selected band's menu
field, while the TM setter updates both bands and the getter accepts either.
The TS-450S/690S/850S use `MX`; on the IC-R8600 Hamlib's AIP name maps to
IP+ via CI-V `1A 07`. These paths have wire and malformed-response fixtures.
Icom DSQL now preserves the three `16 5B` states through rigctld for the
models that claim it in the reference. Values outside 0–2 are rejected;
Hamlib's Icom setter instead maps values above 2 to 0. DSQL is distinct from
CSQL (DCS) and is not exposed through the Boolean `RigFunction` API.
The Kenwood TS-480/590/890S/2000 BC2 paths now use `BC2` to enable and
`BC0` to disable; the shared `BC` query distinguishes modes 1 and 2.
Yaesu NB2 readback now distinguishes noise-blanker mode 2 from mode 1 and
validates the complete reply, as in the reference's NB2 state mapping.
The rigctld NB readback likewise reports only mode 1; the general Swift
noise-blanker API continues to report either active mode as enabled.
TH-D74/D75 SQL now reads and writes the selected band's six-step squelch;
TH-D72/TH-D72A SQL is read-only. At this reference revision, the TH-D72
SQL setter sends `PC`, the power command, so it is deliberately not copied
without independent evidence of the intended squelch write.
TH-D72/D74/D75 VOX gain, TH-D75 audio gain and TH-D74 attenuator are also
implemented with source-derived wire and rigctld tests. TH-F6/F7 squelch,
VOX gain and attenuator and TM-D710/V71 squelch also have wire fixtures.
The [TH-F6/F7 command specification](https://manualzz.com/doc/61707247/kenwood-th-f6a--th-f7e-service-manual)
documents six squelch settings; its Hamlib backend instead reads integer
limits from granularity fields declared as floats. The specification also
confirms the `VXG` digit; Hamlib's getter calculates a Boolean divided by 9,
whereas Swift returns the digit divided by 9. The TM squelch parser validates
the band and hexadecimal level; Hamlib's parser consumes the band as the level.
The original ID-52 now supports DSQL, per its [CI-V reference guide](https://device.report/m/158312c92dcd784a1aa05ba175ebc1a3ad41000045e24e4253f6991f683683bc.pdf#page=6).
IC-R30 attenuator CAT accepts 0, 15, 30 and 45, as shown in the [Icom
advanced manual](https://www.icomeurope.com/wp-content/uploads/2019/07/IC-R30_ENG_PU_2.pdf);
the reference declares 35 instead of 45. Swift uses the manufacturer's command
table and rejects 35 rather than transmitting the unsupported value.
Pegasus level writes use the binary command fields documented in the
[Pegasus programmer's guide](https://www.radiomanual.info/schemi/Vari/Ten-Tec_Pegasus_550_Programmers_reference_guide_V2.pdf).
Readback for these controls and its VOX/ANF/NR functions is local cache,
not a radio query. Binary zero is sent as data followed by the terminator;
the Hamlib reference uses `strlen` on these buffers and truncates at zero.
The TH-F beat-shift setter and getter both use the documented `NSFT`;
Hamlib's getter instead asks for `BC` (band selection).
The December 4 JSON predates these changes and has not been re-measured.
Each remaining row needs a model/direction audit rather than assuming a
refused fake-radio probe is an implementation defect. P05 also retains model/firmware preamp
and level-claim audits in ROADMAP.

For Orion, [Ten-Tec's 565 programming guide, revision 1.2, page 28](https://www.tentec.com/wp-content/uploads/2016/05/565prg_Rev_1.2.pdf)
specifies ASCII digits for VOX and tuner and a decimal number of seconds for
VOX hang. The Swift setter follows that guide instead of Hamlib's `%c` and
float/union formatting. Orion II shares Hamlib's backend, but the 565 guide
is not independent manufacturer verification for the 566 or its firmware.

Upstream master was `9798ce38` when checked; the reference was not rebuilt
for this run. Commits since the recorded `3ac2ed3` review include K4
deadline and split changes, Icom network authentication, and other transport
and test changes. They have not been fully reviewed or ported, and the
reviewed-implementation watermark has not advanced.

Reproduction:

```sh
(cd Tools/SwiftRigControlTools && swift build --disable-sandbox --product HamlibDiffClient)
HAMLIB_BUILD="$PWD/.build/HamlibParityReference" python3 Scripts/hamlib-coverage.py --jobs 24 --directions --json Documentation/HAMLIB_OPERATIONS_2026-12-04.json --markdown /tmp/parity-table.md
```
