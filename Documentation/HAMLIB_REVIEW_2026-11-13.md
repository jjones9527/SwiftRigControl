# Hamlib upstream review — 2026-11-13

## Follow-up baseline — 2026-11-27

Local `main` at `db3ddde` was clean and 21 commits ahead of the locally recorded `origin/main`. Xcode build-for-testing succeeded; the full SwiftRigControl-Package test plan passed 1,773 tests, with 57 hardware tests skipped and no failures. Hardware validation remains dependent on user feedback.

Compared Hamlib master `1b3fb4a6a30652c37a45b38cd766f5de515231b3` with `3fd5b99bda66915bce39252174bacad0949ec86b`, and maintenance branch `214bf9d275f218fd40169785c27e819c0f355d4a` with `5b2ad5a23a07efb7798ffcf03daa0aeac34c9c92`. The master delta includes FT-600 RX record, mode and passband fixes; an Icom network retransmit-range fix; and build, CI, and test infrastructure changes. The maintenance branch adds the two FT-600 fixes. SwiftRigControl has no FT-600 backend or corresponding Icom network retransmission path, so no direct port was identified. Hamlib 4.7.2 remains the latest published release; the published advisory list still contains eight entries. This count is not a fresh applicability assessment.

Next software work: fix split-mode set and read targeting with selected-VFO restoration; add per-radio level gating using manual and field evidence; and audit antenna selection by model and band. Request hardware feedback as radios become available, recording model, firmware, operation, result, and CAT logs where available.


Compared the reviewed baseline `9199f8a239aed26b5eb0ee9c1a73bf51580483ce`
with freshly fetched master `1b3fb4a6a30652c37a45b38cd766f5de515231b3`
(November 10). Also checked maintenance branch Hamlib-4.7 at
`214bf9d275f218fd40169785c27e819c0f355d4a`, releases, and published security
advisories. Used an isolated temporary clone; the existing Hamlib checkout
and review watermark remain unchanged. The applicable G90 fix and the first
TX-meter increment have now been implemented locally; see validation below.

## Findings

| Upstream change | Local impact | Recommended work |
| --- | --- | --- |
| [G90 SWR validation](https://github.com/Hamlib/Hamlib/commit/f78a899fe) | Direct bug candidate. `IcomCIVProtocol.getSWRMeter()` checks response lengths but passes unchecked BCD to `BCDEncoding.decodeLevel`. For example, `02 2C` is accepted despite an invalid decimal nibble. | First: validate the G90 response command and BCD digits before decoding. Add valid, malformed, wrong-command, and rejection-response tests. Preserve the existing separate RFPOWER malformed-BCD workaround. |
| [K4 power meter](https://github.com/Hamlib/Hamlib/commit/b7a9bfab7) | Applies to the pending Elecraft TX-meter feature. Upstream now uses one `PO` query and validates exactly four decimal digits. Watts are raw / 10; normalized RFPOWER_METER is raw / 1000. | Use this implementation as the reference when adding K4 TX meters; do not derive power from the previous bar-graph path. Include low-power and malformed-response cases. |
| [Yaesu narrow flag validation](https://github.com/Hamlib/Hamlib/commit/1b3fb4a6a) | Upstream rejects `NA` values other than 0 or 1. Our current filter reader queries `SH0` and has no `NA` query path. | No direct port. Carry the validation requirement into future exact-bandwidth support. The existing SH reader is a separate implementation, not proof of equivalent bandwidth behavior. |
| [Daemon socket ownership](https://github.com/Hamlib/Hamlib/commit/a31705698) and [merge](https://github.com/Hamlib/Hamlib/commit/dba524fef) | Hamlib duplicates descriptors before wrapping input/output FILE streams, preventing multiple closes of the accepted descriptor. It also raises the listen backlog and adds session stress tests. Our server owns an NWConnection and cancels it; it does not use fdopen/fclose on shared descriptors. | No direct C fix to port. Concurrent connect/disconnect testing remains a useful future server check. |

The net master diff touches 19 files. Its four new first-parent entries
are the three radio fixes and the daemon-client merge. Inspecting the net
tree diff avoids mistaking old history exposed by shallow boundaries for
new work.

## Maintenance branch, releases, and advisories

Hamlib-4.7 includes the same three November 10 radio fixes. Its November 5
changes address C frontend startup/cleanup, asynchronous reader lifetime,
pipe creation, pthread error handling, Morse queue initialization, queue
release on oversized text, empty Morse text, and the settling delay when
no rig port exists. These are not directly portable to our Swift backend
architecture; no corresponding pthread/FIFO implementation was identified
in the reviewed Swift paths.

The [latest published release](https://github.com/Hamlib/Hamlib/releases/tag/4.7.2)
remains 4.7.2 (June 21). The GitHub releases API returned no newer release.
The [published advisory feed](https://github.com/Hamlib/Hamlib/security/advisories)
returned eight advisories, none published or updated after the November 4
baseline. This does not replace the earlier advisory applicability review.

## Order for continuing parity work

1. Port and test the G90 SWR validation fix.
2. Resume ROADMAP 5.10.4 Kenwood/Elecraft TX meters, using the corrected K4
   PO behavior above.
3. Continue the separately tracked split-mode VFO targeting and antenna
   capability gaps.

## Implementation and validation

Implemented locally on November 13:

- G90 SWR rejects malformed BCD digits, wrong command echoes, and invalid
  lengths. NAK is reported as a command rejection. The existing RFPOWER
  full-scale workaround remains covered by its regression tests.
- K4 power uses one PO query, exactly four ASCII decimal digits, watts =
  raw / 10 and normalized power = raw / 1000. SWR and ALC use validated
  TM records, matching Hamlib's field scaling.
- TS-590S/SG SWR, compression and ALC consume all three RM replies before
  validating their fields. Power reads IF to check TX state (this backend
  has no Hamlib-style PTT cache), then SM0. Watts use Hamlib's calibration
  and rounding; normalized power uses raw / 30 independently.
- Catalog capabilities and rigctld expose these meters only on the
  implemented models. Remaining TS-480/2000/890S/990S, K3/K3S/KX and Flex
  meter work is still tracked in ROADMAP 5.10.4.

Xcode build-for-testing succeeded. The full Xcode test run passed:
**1,404 passed, 0 failed, 57 skipped** (1,461 total). Regression coverage
includes malformed replies, valid calibration points, RX power behavior,
RM reply consumption, unsupported-model gates, and rigctld numeric output.
No hardware validation was performed.

The watermark remains at the previous baseline until this work is landed;
this document records the disposition through `1b3fb4a6a`.

## Field feedback for the unreleased batch

These checks are optional and depend on access to each model. Record the
radio model and firmware, library revision, transport, command or API call,
front-panel result, readback and errors. Restore the original settings after
checking; never assume a mock-tested behavior has been hardware-verified.

- IC-7610: compare main and sub mode and DATA indicators before and after
  setting and reading split mode. Confirm the selected receiver is unchanged.
  Check ANT1/ANT2 and RX antenna option readback and selection.
- IC-7600: check ANT1/ANT2 and the RX antenna option, including whether a
  plain antenna selection preserves the existing RX setting.
- TS-480SAT/HX: compare ANT1/ANT2 selection and readback with the front panel.
- TS-590S/SG, TS-890S, TS-990S: compare selected transmit antenna and
  readback with the front panel. Confirm RX antenna and drive settings remain
  unchanged; on TS-990S check each operating band and configured port count.
- K3/K3S and K4: check antenna selection and readback; record installed tuner
  or antenna-switch hardware. K4 ANT2/ANT3 require a KAT4.
- G90: check SWR readback and documented microphone-gain CAT behavior.
  NR and compressor level commands remain gated pending contrary evidence.
- For newly added TX meters or PTT tests, use a suitable dummy load and low
  power, and compare the displayed meter with API and rigctld readings.

## Follow-up: Flex TX meter capability audit (2026-11-14)

Checked the registered capability masks and get-level callbacks in the
reviewed Hamlib tree; the relevant source files are unchanged between
`9199f8a239` and `1b3fb4a6a3`.

| Definition | Hamlib registration | TX meters |
| --- | --- | --- |
| Flex 6000 CAT | `F6K_LEVEL_ALL`, `flex6k_get_level` | None |
| PowerSDR / Thetis | `POWERSDR_LEVEL_ALL`, `powersdr_get_level` | Normalized power, watts, SWR |
| SDR-Console | `TS2000_LEVEL_GET`, `ts2000_get_level` | Normalized power, SWR, ALC, compression |
| PiHPSDR | `PIHPSDR_LEVEL_ALL`, `pihpsdr_get_level` | None; RFPOWER and COMP are controls |
| Native SmartSDR A–H | `SMARTSDR_LEVEL` | None |

The unused `SDRCONSOLE_LEVEL_GET` macro does not describe the registered
SDR-Console model. Enabled the existing TS-2000 meter path for this
model and removed PiHPSDR's unsupported power/compression meter flags.
Other control capability differences are outside this TX meter audit.
Verified with Xcode: 1,550 tests passed, 57 skipped; hardware checks remain.
