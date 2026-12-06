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
midpoint writes are also refused. BAND_SELECT still has binary Yaesu
setters and the FT-920 to investigate; newcat getters are not implemented
by Hamlib. Other rows include ARO, DSQL, AIP, BC2 and model-specific controls.
Each needs a model/direction audit rather than assuming a refused fake-radio
probe is an implementation defect. P05 also retains model/firmware preamp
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
