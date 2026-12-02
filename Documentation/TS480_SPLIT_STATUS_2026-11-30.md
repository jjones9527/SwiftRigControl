# TS-480 split status — 2026-11-30

TS-480SAT/HX now use an explicit `ts480` split profile. Its default setter
retains FR0 followed by FT1/FT0. Routing reads use FR then FT; Boolean status
uses IF's split flag independently of the public VFO type.

## Manufacturer evidence

[Kenwood PC Control Command Reference for TS-480HX/SAT](https://www.kenwood.com/i/products/info/amateur/ts_480/pdf/ts_480_pc.pdf),
printed pp. 9–11 (PDF pages 10–12), defines:

- FR as receiver selection, with codes 0/1 for A/B and 2 for memory.
- FT as transmitter selection with the same codes, invalid when FR selects memory.
- IF P12 as simplex/split state, independent of selector representation.
- IF P2 and P15 as space fields, including a significant final space.

Accordingly, routing rejects FR2 before querying FT, and rejects memory TX
identity instead of fabricating an A/B value. Boolean memory-state reads
remain available through IF. The mapping is scoped to both TS-480 factories;
custom adapters sharing only meter formats retain their existing defaults.

## Controlled differential evidence

Measured Hamlib revision: upstream master `49d0aeb3d6c6f2dd78623f973e057869ee8fa374`.
The [raw results](TS480_SPLIT_DIFFERENTIAL_2026-11-30.json) contain 12 complete
cases, without reference/client errors or empty traces. The two catalog
variants share Hamlib model 2028; these are not independent backend tests.

| Outcome | Cases | Meaning |
| --- | ---: | --- |
| MATCH | 4 | All tested default setter frames agree. Query/verification traffic can differ. |
| MATCH-OTHER-QUERY | 4 | RX A read values agree; Hamlib uses IF while Swift uses FR/FT. |
| VALUE-DIFF | 4 | RX B read values differ, retained explicitly below. |

Each variant has four A/B receive/split combinations plus default enable
and disable. The differing reads are identical across variants:

| Initial selection | Reference values | Swift values |
| --- | --- | --- |
| RX B, split off, TX B | `0`, `VFOA` | `0`, `VFOB` |
| RX B, split on, TX A | `1`, `VFOB` | `1`, `VFOA` |

Swift follows the explicit FR/FT reply mapping above. Hamlib's shared
IF path combines IF[30] with cached receiver state. The JSON retains these
value and query differences; they are not normalized into matches. This
fixture comparison does not establish the physical radio's behavior, nor
complete all split targeting or reference-compatibility work.

Four new Swift tests cover 21 scenarios across factory routing, bridge
framing, memory exclusion/status, malformed selectors and IF fields.
Six added concurrency cases hold either selector reply, including failure,
while a frequency read waits. All 1,552 Swift tests in 125 suites pass,
without compiler warnings. Documentation checks, eight fixture tests,
seven audit regressions and the differential client build pass. Hardware
verification remains pending.

## Remaining older-model review

The original three RX-B/split-off differences for TS-940S, TS-450S and
TS-690S remain open. Indexed [TS-940 operating instructions](https://www.kenwood.com/usa/Support/pdf/TS-940.pdf#page=21) establish A/B
split use, but do not resolve the required IF wire-field interpretation.
Direct downloads of the older Kenwood USA PDFs returned HTTP 403 during
this review. [TS-950SDX's official product page](https://www.kenwood.com/i/products/info/amateur/ts950sdx.html) establishes split and computer
control features, but does not establish their CAT command encoding. Those
models do not inherit this TS-480 mapping.

See [the original six-model report](SPLIT_DIFFERENTIAL_2026-11-30.md) and
[the execution plan](PARITY_EXECUTION_PLAN.md) for remaining work.

## Reproduce

After building HamlibDiffClient in `Tools/SwiftRigControlTools`:

```sh
HAMLIB_BUILD="$PWD/.build/HamlibParityReference" python3 Scripts/hamlib-split-diff.py \
  --radio 'Kenwood TS-480SAT' --radio 'Kenwood TS-480HX' \
  --json .build/ts480-split-differential.json
```
