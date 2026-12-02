# Targeted Kenwood split differential — 2026-11-30

Measured Hamlib revision: upstream master `49d0aeb3d6c6f2dd78623f973e057869ee8fa374`.
This is a six-model software comparison against explicit serial fixtures,
not a catalog-wide or hardware parity certification.

The final [raw evidence](SPLIT_DIFFERENTIAL_2026-11-30.json) records **36
complete cases**, with no empty command traces or reference/client errors.
All **12 setter cases agree on set frames**; **21 of 24 getter cases agree
on values**. Three getter differences remain unresolved.

| Catalog model | Cases | Matching cases | Value differences |
| --- | ---: | ---: | ---: |
| TS-990S | 6 | 6 | 0 |
| TS-890S | 6 | 6 | 0 |
| TS-940S | 6 | 5 | 1 |
| TS-570D | 6 | 6 | 0 |
| TS-450S | 6 | 5 | 1 |
| TS-690S | 6 | 5 | 1 |

Each model has four `s` reads across initial RX A/B and split off/on,
plus enable from RX A/split off and disable from RX A/split on. These tests
do not establish arbitrary requested-target setter support, TX-active IF
interpretation, memory TX routing, rejection behavior or hardware state.
Those require separate fixtures and evidence. TS-570S shares the explicitly
mapped backend and has Swift factory tests; it was not separately probed here.

## What matching means

The JSON's `MATCH` status means getter values and query lists agree, or
setter command lists agree. It does **not** mean every byte sent is identical.
For example, Hamlib 49d0aeb can verify TS-990 setters with FA while Swift
uses ID. Raw query, verification, reply and setter frames are retained.
No receiver-name normalization hides Main/Sub, A/B or `currVFO` differences.

The fixture answers explicit startup and status queries and models the
relevant FR/FT, SP and CB/TB transitions. It does not model RF behavior.
Unknown queries do not receive generic success. Nonzero reference exits,
timeouts and empty traces are errors or incomplete evidence, never matches.
Eight offline tests protect these boundaries and fixture state transitions.

Both caches must be addressed: `cache_timeout=0` disables the public Hamlib
cache, but the Hamlib Kenwood backend independently caches IF for 500 ms
(`kenwood.c:340-356`). The reference command sequence includes `pause 1`
after startup to expire that cache. Earlier cache-hit/empty-trace attempts
are not included in these final totals. Full source SHA and reported version
are checked before execution.

## Corrections driven by the measurements

- TS-990 routing uses its dedicated TB getter: Main when off, Sub when on.
- The bridge preserves Main/Sub names instead of flattening them into A/B.
- TS-570 status compares FR/FT, correctly reporting reverse split. Its bridge
  preserves the backend's split-off `currVFO` alias while the Swift API can
  still return an explicit A/B selection.
- TS-890 Boolean split status reads TB independently of memory TX identity.
  Memory Boolean behavior is covered by Swift tests, not this differential.

The [split report](SPLIT_STATUS_PARITY_2026-11-30.md) links primary source
functions and records the accompanying malformed-response, controller,
bridge, memory-state and concurrency tests. All 1,548 Swift tests in 124
suites pass without compiler warnings; hardware verification remains pending.

## Unresolved differences

> **Resolved 2026-12-02** as an intentional difference; see the
> [bridge parity report](BRIDGE_PARITY_2026-12-02.md#split-differential-re-run).
> Hamlib's `VFOA` comes from its cached current VFO, not the radio.

For **TS-940S, TS-450S and TS-690S**, initial RX B with split off produces:

| Reference | Swift |
| --- | --- |
| `0`, `VFOA` | `0`, `VFOB` |

The Hamlib shared IF getter combines IF[30] with its cached current receiver
(`kenwood.c:2363-2400`); Swift currently reports the selected receiver as TX
when split is off. Both report split off. The fixture's state model alone
cannot establish the physical radio's correct TX interpretation. Manufacturer
command evidence and, where possible, a front-panel trace must resolve this
before either side's result is promoted to verified model parity. The
mismatches remain in the JSON and execution backlog.

## Reproduce

Build the client in `Tools/SwiftRigControlTools` with
`swift build --product HamlibDiffClient`, then from the repository root:

```sh
HAMLIB_BUILD="$PWD/.build/HamlibParityReference" python3 Scripts/hamlib-split-diff.py \
  --json .build/split-differential.json
python3 Scripts/test_hamlib_split_diff.py
```

Use `--radio 'Kenwood TS-990S'` to focus the run. The harness now also
includes the [TS-480 follow-up](TS480_SPLIT_STATUS_2026-11-30.md); an unfiltered
run therefore includes those extra variants, outside this report's original
36-case totals. The configured reference
folder must contain a current upstream source/build and its `tests/rigctl` executable.
