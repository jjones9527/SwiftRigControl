# Split-state read correctness — 2026-11-30

This P04 slice corrects direct Swift split-state getters and tightens the
status parsing shared with the bridge. It does not complete all split
routing, requested TX targets or hardware verification.

## Corrected behavior

**Kenwood:** `getSplit()` now follows the same status path as
`getSplitRouting()`: IF's split flag at index 32, or the TS-990's CB/TB
path. FT is a transmit selector and cannot by itself establish split.
Tests deliberately provide a contradictory FT response and confirm that
only the authoritative IF query is sent. Receive VFO A/B and split on/off
are independent. IF's transmit, VFO and split fields must contain valid
binary state values; malformed data fails and releases transaction ownership.

**Yaesu without ST:** direct reads compare the FT transmit selection with
VS's receive selection where the model supports VS. For example, RX B and
TX B report split OFF; the previous getter returned ON solely because FT
selected B. Models without a verified receive selector retain the existing
A assumption; this pass does not invent a query for them.

**Yaesu status validation:** ST and FT replies require exactly one status
character after the command identifier. Unknown values and trailing fields
fail. Shared newcat ST permits 0/1. FT-891's dedicated preset additionally
permits ST2 (split +5 kHz), through `supportsOffsetSplitStatus`. Custom
quirks that intentionally emulate that documented behavior must opt in.
The legacy non-ST FT path retains its existing accepted 0/1 and 2/3
encodings; the audited ST routing path accepts FT status 0/1, as the
Hamlib backend does. Setter digits 2/3 do not establish status digits.

The direct and routing getters use the same strict parsing. Existing CAT
transaction gates continue to cover the full query sequence.

## Source evidence

Measured Hamlib revision: upstream master `49d0aeb3d6c6f2dd78623f973e057869ee8fa374`.

- [kenwood.c](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/kenwood.c#L2305):
  `kenwood_get_split_vfo_if` reads IF[32], with malformed values rejected.
- [newcat.c](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/yaesu/newcat.c#L2908):
  the FT fallback compares transmit with current receive selection; its
  shared ST parser accepts only 0/1 around line 8496.
- [ft891.c](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/yaesu/ft891.c#L443):
  the model-specific backend documents 2 as split +5 kHz. Swift preserves
  that documented value while rejecting arbitrary nonzero status bytes.

The TS-990 CB/TB path was already implemented and tested in the routing
getter; this pass reuses it for direct boolean reads.

## Validation

Seven new Swift tests exercise 30 parameterized scenarios:

- TS-590SG receive A/B crossed with split OFF/ON, plus malformed IF fields
  followed by valid queries.
- TS-990 direct reads with TB0/TB1.
- FTDX-3000 (FT2/3) and FTDX-9000 (FT0/1), each with all RX/TX combinations.
- FT-710 malformed ST fields, FT-991A malformed FT fields, and FT-891's
  exact ST2 exception versus malformed variants.

The initial focused run passes 98 tests in 19 suites. The final full suite
passes **1,516 tests in 120 suites**, including the additional FT-891
regression, with no build warnings. Public documentation checks and all
seven offline audit regressions pass. These are software wire tests
using actual catalog factories and controlled replies, not RF tests or a
new catalog-wide differential run.

Reproduce with:

```sh
swift test --filter 'Split|KenwoodProtocolTests|QRPLabs'
swift test
```

## TS-990 setter and bridge request follow-up

The TS-990's split setter now follows the dedicated branch in Hamlib
[`kenwood_set_split_vfo`](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/kenwood.c#L2114):
select Main with CB0 before enabling TB1; disable with TB0 while preserving
receive selection. Swift retains its existing ID verification after each
set command. Generic FT commands were incorrect for this model.

Both stages execute under the existing CAT gate. Tests pause a successful
verification or a rejection, queue a frequency read, and confirm it runs
only after the split sequence completes or fails. Rejection of Main
selection stops before TB1. Rejection at either stage drains the pending
ID reply before releasing ownership. If TB1 fails after successful CB0,
Main may remain selected: transaction serialization does not provide
hardware-state rollback.

The bridge now validates explicit split target names before calling a radio:

- Enable accepts B/Sub for its existing split route. A/Main reverse split
  returns unsupported instead of acknowledging a discarded target.
- Disable validates the supplied TX name, then uses the model's existing
  split-off path to join RX/TX, matching Hamlib's handling of that argument.
- For `vfo_opt=1` split setters, only A/Main receive prefixes are accepted.
  B/Sub, `currVFO`, memory and other unimplemented prefixes fail parsing
  rather than being discarded.
- Extra trailing arguments fail in both short and long forms.

These are explicit validation boundaries around the legacy routing API.
Accepting B/Sub does not certify every model's receive selection, reverse
split, or current-VFO behavior. Other families retain their existing default
setter paths and still require the model-specific routing audit.

Seven additional tests cover 37 scenarios: enable/disable wire commands,
unsupported/unknown TX targets across four families, parser prefixes and
trailing arguments, bridge framing, and successful/rejected TS-990
transactions with queued reads. The latest full suite passes **1,523 tests
in 121 suites**, with no warnings. Hardware validation remains pending.

The generic ACK-radio differential attempt did not establish a reference
comparison: it uses ID000 and has no TS-990 CB startup-query reply, so no
Hamlib set frames were captured. No match count or wire-parity claim is
derived from that attempt. The evidence for this setter is the dedicated
Hamlib backend branch plus controlled Swift wire/transaction tests. A
model-specific reference fixture remains P19 work.

## Yaesu ST transmit routing

ST determines split state independently of TX selection. FT-710 now queries
ST then FT for both split states; it no longer assumes split TX is B or
infers split-off TX from VS. FTDX-10 reports B while split is on. FTDX-101D,
FTDX-101MP and FTX-1 report Sub while split is on. All four query FT when
split is off; the Main/Sub models preserve those public VFO identities.
FT-891 retains its dedicated ST-only A/B routing, including ST2.

Evidence is Hamlib 49d0aeb [newcat_get_split and newcat_get_tx_vfo](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/yaesu/newcat.c#L8333)
and the [FT-891 backend](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/yaesu/ft891.c#L443).
Custom adapters without verified model identity query FT rather than
inheriting a fixed split-on route. Explicit FT-891 offset-status/no-FT
quirks retain their dedicated routing.

Five new tests cover 26 scenarios: independent ST/FT states, fixed routes,
split-off Main/Sub identities, malformed FT replies and queued frequency
reads while FT succeeds or fails. Existing bridge and transaction tests
now use the corrected query sequence. The full suite passes **1,528 tests
in 122 suites**; public documentation checks, seven offline audit tests and
the differential client build also pass. This is source-backed mock coverage;
no new hardware or Hamlib differential comparison is claimed. Hamlib also
checks memory/VFO mode after FT; resolving memory routing remains open here.

## Kenwood FR/FT setters and TS-890 status

TS-590S, TS-590SG, TS-890S, TS-2000, TS-850S and TS-870S now select
receive A with FR0 before applying FT1 (enable) or FT0 (disable). Previously
FT1 alone could leave RX B/TX B and therefore fail to enable split. FR can
clear split, so the transmit selector is always applied last. Both writes
and their ID verification replies retain transaction ownership. A rejected
FR stops before FT; a rejected FT may leave receive A selected. No rollback
or atomic radio-state guarantee is implied.

The implementation follows [kenwood_set_split_vfo](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/kenwood.c#L2107).
These factories explicitly register that backend in
[ts590.c](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/ts590.c#L1907),
[ts890s.c](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/ts890s.c#L675),
[ts2000.c](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/ts2000.c#L1909),
[ts850.c](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/ts850.c#L237) and
[ts870s.c](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/ts870s.c#L665).
The Bool API deliberately reapplies the default A/B route, without Hamlib's
cached no-op optimization; it does not accept reverse/current/memory targets.
Custom adapters without verified model identity retain their legacy FT path.

TS-890S readback separately follows its
[dedicated FT/TB getter](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/ts890s.c#L474),
instead of inheriting the shared IF path. FT reports A/B selection and TB
reports split independently. Strict parsing rejects malformed fields rather
than guessing; FT3 memory routing returns unsupported because the public
VFO type cannot represent memory. The subsequent direct-status correction below removes that limitation from
the Boolean getter; full memory routing remains unsupported.

Five new tests cover 31 scenarios: six factories starting at RX B/TX B for
both split requests, rejection/drain at either setter stage, independent
TS-890 FT/TB values, malformed or unrepresented routing, and queued frequency
reads through successful/failed TB replies. The latest full suite passes
**1,533 tests in 122 suites**, without compiler warnings. Public documentation
checks, seven offline audit tests and the differential client build pass.
This is Hamlib 49d0aeb source and controlled Swift fixture evidence; no new hardware
or Hamlib differential comparison is claimed.

## TS-480 / TS-570 and independent split profiles

TS-480SAT and TS-480HX now explicitly select the FR0 then FT1/FT0 path.
The Hamlib TS-480 backend registers
[kenwood_set_split_vfo](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/ts480.c#L1661).
TS-570D/S follow their
[dedicated setter](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/ts570.c#L571):
explicit receive A selects FR0; enabling additionally sends FT1, while
split off ends after FR0. The backend relies on receive selection clearing
split, which the stateful fixture models; hardware verification is pending.

`KenwoodSplitProfile` separates these commands from tone-table identity and
meter wire formats. It provides legacy FT, FR/FT, TS-570, TS-890 and TS-990
paths. The optional initializer argument permits a custom adapter to select
an independently verified profile. Nil retains the mapped model defaults
and the pre-existing TS-990 meter-profile compatibility default; an unmapped
adapter sharing TS-480 level settings does not gain FR/FT behavior implicitly.
Split setters, routing getters and temporary split-mode receive selection
use the same resolved profile. Other mode/level formats remain separate.

Four new tests cover 28 cases, with four additional TS-480 cases in the
existing stateful setter test. Fixtures start with RX B and the opposite
split state to the request, including active split before disable. Coverage
includes TS-570's FR-only disable, queued reads, rejection/drain at each
applicable stage, and custom profiles independent of tone/meter identity.
The latest full suite passes **1,537 tests in 122 suites**, without compiler
warnings; documentation checks, seven offline audit tests and the parity
client build pass. Evidence remains Hamlib 49d0aeb source and Swift fixtures,
without a new Hamlib differential or hardware parity claim.

## TS-450S / TS-690S / TS-940S legacy audit

TS-450S and TS-690S now explicitly select the FR/FT profile, following
[ts450s.c:245](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/ts450s.c#L245) and
[ts690.c:181](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/ts690.c#L181).
Ten factory entries now use verified FR0 then FT1/FT0 default setters.

TS-940S instead registers `kenwood_set_split` in
[ts940.c:178](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/ts940.c#L178).
That [dedicated path](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/kenwood.c#L2270)
sends SP1/SP0, not FT. Its explicit `sp` split profile retains IF status
readback; the setter does not select a requested RX/TX VFO. This does not
complete the TS-940 routing getter or explicit bridge target audit.

Three new tests add ten cases for legacy bridge commands and TS-940 state
and rejection/drain behavior. Expanded existing tests add sixteen cases for
TS-450S/690S state transitions, queued operations and custom adapters sharing
level settings. The latest suite passes **1,540 tests in 122 suites** without
compiler warnings; documentation checks, seven offline audit tests and the
parity client build pass. No new hardware or differential claim is made.

TS-950S/SDX have no split hooks in Hamlib `ts950.c`; their current legacy
Swift path is not promoted to verified parity. Manufacturer evidence and
capability reconciliation remain open for those entries.

## Differential-driven status and receiver-identity corrections

A dedicated six-model differential fixture replaces the inadequate ACK-only
attempt for this slice. See the [measured report](SPLIT_DIFFERENTIAL_2026-11-30.md)
and its raw JSON for differences, cache controls and precise match criteria.

- TS-990 uses its actual
  [dedicated TB getter](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/ts990s.c#L770):
  split off reports Main and split on reports Sub. CB is not part of this
  readback. This supersedes the earlier CB-derived split-off result above.
- TS-890 direct `getSplit()` reads TB without requiring FT to fit the VFO
  type. Memory transmit therefore no longer prevents Boolean status reads;
  `getSplitRouting()` and the bridge routing command still reject memory.
- TS-570D/S status uses the model's
  [FR/FT getter](https://github.com/Hamlib/Hamlib/blob/49d0aeb3d6c6f2dd78623f973e057869ee8fa374/rigs/kenwood/ts570.c#L518)
  rather than shared IF. Different selectors indicate split, including
  reverse B/A routing. Boolean reads support memory selectors; public memory
  TX identity remains unavailable. With split off the bridge preserves the
  backend's `currVFO` alias; the Swift routing API returns the explicit A/B TX.
- The bridge preserves Main/Sub names from mapped Kenwood and Yaesu getters,
  instead of flattening those identities into VFOA/VFOB. A/B models keep their
  existing names. Clients must accept the model's actual receiver names.

Eight new Swift tests cover 40 scenarios across direct status, malformed
replies, memory Boolean reads, six model bridge identities, TS-570 reverse
routing and queued FR/FT reads. The latest full suite passes **1,548 tests in
124 suites**, without compiler warnings. Eight new offline fixture checks,
seven existing audit regressions, documentation checks and the client build
pass. Hardware validation remains pending.

## TS-480 manufacturer follow-up

TS-480SAT/HX now read explicit FR/FT selection, avoiding shared IF inference
for routing and reverse split. IF's separate split flag supports Boolean
memory-state reads; memory RX rejects routing before the invalid FT query.
The [TS-480 report](TS480_SPLIT_STATUS_2026-11-30.md) cites the command guide,
records 12 controlled differential cases and preserves four value differences.
The original older-model differences remain open; they do not inherit this
mapping. Latest validation: 1,552 Swift tests in 125 suites, no compiler warnings.

## Remaining P04/P16 work

Requested TX-VFO setters, bridge current-VFO tracking, split-frequency/mode
targeting across all families, memory-mode TX routing, and restoration after
failed temporary selections remain separate audits. The TS-990 setter
corrections above do not certify unaudited models or every routing getter. Hardware
validation remains pending, and the 49d0aeb catalog baseline is unchanged.
See the [catalog-wide execution plan](PARITY_EXECUTION_PLAN.md).
