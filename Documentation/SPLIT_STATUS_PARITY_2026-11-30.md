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
FT retains the existing accepted 0/1 and 2/3 encodings.

The direct and routing getters use the same strict parsing. Existing CAT
transaction gates continue to cover the full query sequence.

## Source evidence

Pinned Hamlib commit: `49d0aeb3d6c6f2dd78623f973e057869ee8fa374`.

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

## Remaining P04/P16 work

Requested TX-VFO setters, bridge current-VFO tracking, split-frequency/mode
targeting across all families, ST-model TX routing, and restoration after
failed temporary selections remain separate audits. This change does not
alter those setters or certify every existing routing getter. Hardware
validation remains pending, and the pinned catalog baseline is unchanged.
See the [catalog-wide execution plan](PARITY_EXECUTION_PLAN.md).
