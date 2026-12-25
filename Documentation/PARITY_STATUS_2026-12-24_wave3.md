# Hamlib parity re-measurement after backlog wave 2 (2026-12-24)

**Measured Hamlib revision:** upstream master `ba5c3640c` (2026-12-23), the same commit as
[PARITY_STATUS_2026-12-24](PARITY_STATUS_2026-12-24.md). A fresh in-tree build of it (configured
with the workflow's flags, every simulator built with `make -C simulators check`) reports
`rigctl Hamlib 5.0.0~git 2026-12-24T01:58:48Z SHA=ba5c3640c`.

**Measured Swift revision:** `main` at `5a6de7f` (PR #116, backlog wave 2, on top of wave 1 in
PR #115). The earlier page measured `ffac65a` (PR #111).

This is a measurement record. Hamlib did not move between the two runs, so every row that changed
did so on the Swift side.

## Result

| Harness | Rows | Verdicts | Against the newest committed baseline |
| --- | ---: | --- | --- |
| `hamlib-level-diff.py` | 1073 | 344 MATCH, 701 BOTH-REFUSE, 28 DIFF | [2026-12-22](HAMLIB_LEVELS_2026-12-22.json): 0 changed. New baseline: [2026-12-24](HAMLIB_LEVELS_2026-12-24.json) |
| `hamlib-bridge-diff.py` | 128 | 82 MATCH, 42 CAPABILITY, 4 DIFF | [2026-12-22](HAMLIB_BRIDGE_DIFF_2026-12-22.json): 0 changed |
| `hamlib-power-diff.py` | 7598 | 7540 MATCH, 58 SKIPPED | [2026-12-22](HAMLIB_POWER_2026-12-22.json): 0 changed (compared row by row) |
| `hamlib-icom-lan-diff.py` | 3 | 3 MATCH | [2026-12-07](HAMLIB_ICOM_LAN_2026-12-07.json): 0 changed. New baseline: [2026-12-24](HAMLIB_ICOM_LAN_2026-12-24.json) |
| `hamlib-trusdx-diff.py` | 16 | 13 MATCH, 3 BOTH-REFUSE | [2026-12-07](HAMLIB_TRUSDX_DIFF_2026-12-07.json): byte-identical |
| `hamlib-parameter-diff.py` | 680 | 312 MATCH, 368 BOTH-REFUSE | [2026-12-24](HAMLIB_PARAMETERS_GET_2026-12-24.json): byte-identical |
| `hamlib-receiver-diff.py` | 68 | 59 MATCH, 3 MATCH-OTHER-QUERY, 3 SET-MATCH-WITH-MEMORY-ESCAPE, 2 SET-DIFF, 1 REFERENCE-OR-SWIFT-ERROR | [2026-12-24](HAMLIB_RECEIVER_DIFF_2026-12-24.json): 6 SET-MATCH-WITH-VFO-SELECTION → MATCH. Baseline replaced |
| `hamlib-bridge-connection-diff.py` | 30 | 20 MATCH, 10 INTENTIONAL | First baseline: [2026-12-24](HAMLIB_BRIDGE_CONNECTION_2026-12-24.json) |
| `hamlib-split-diff.py` | 48 | 37 MATCH, 4 MATCH-OTHER-QUERY, 7 VALUE-DIFF | First baseline: [2026-12-24](HAMLIB_SPLIT_DIFF_2026-12-24.json) |
| `hamlib-kenwood-antenna-diff.py` | 17 | 17 MATCH | First baseline: [2026-12-24](HAMLIB_KENWOOD_ANTENNA_2026-12-24.json) |
| `hamlib-yaesu-antenna-diff.py` | 46 | 26 MATCH, 4 MATCH-OTHER-QUERY, 13 VALUE-DIFF, 3 SIM-NO-REPLY | First baseline: [2026-12-24](HAMLIB_YAESU_ANTENNA_2026-12-24.json) |
| `hamlib-smartsdr-diff.py` | 232 | 160 MATCH, 16 DIFFER, 8 wire DIFFER / values MATCH, 48 wire MATCH / values DIFFER | First baseline: [2026-12-24](HAMLIB_SMARTSDR_DIFF_2026-12-24.json) |
| `hamlib-serial-audit.py` | 139 | 138 MATCH, 1 DIFF | First baseline: [2026-12-24](HAMLIB_SERIAL_AUDIT_2026-12-24.json) |
| `hamlib-diff-audit.py` | 1904 | 524 MATCH, 750 SIM-NO-REPLY, 237 SET-DIFF, 150 VALUE-DIFF, 140 OURS-ERROR, 46 BOTH-ERROR, 30 MATCH-OTHER-QUERY, 19 HAMLIB-ERROR, 4 MATCH-NO-VERIFY, 4 BOTH-UNSUPPORTED | No committed baseline. Earlier 2026-12-24 run: 508 MATCH, 256 SET-DIFF, 151 VALUE-DIFF, 136 OURS-ERROR, the rest equal (counts only; that run kept no per-row JSON) |

The six harnesses that had no committed JSON baseline have the same tallies as on the earlier
2026-12-24 run; their first baselines are committed here, so the weekly
[Hamlib parity](HAMLIB_PARITY_WORKFLOW.md) job compares them from now on.

## The rows that changed

All on our side, all towards Hamlib.

- **Receiver, 6 rows SET-MATCH-WITH-VFO-SELECTION → MATCH:** IC-7300 `N 5000`, `C 885`,
  `\set_ctcss_sql 885`; IC-9700 `N 5000`, `R +`, `O 600000`. We used to send `07 00` before the
  set frame; now we send the set frame alone, as Hamlib does (for example `FE FE A2 E0 10 04 FD`
  for `N 5000` on the IC-9700). This is wave 1's "no VFO select for current-VFO rigctld requests on
  Icom" (`25d4f3a`).
- **Levels, verdict unchanged:** Xiegu G90 `L PBT_IN -150` stays BOTH-REFUSE, but our bridge now
  answers `RPRT -11` (feature not available), Hamlib's code, instead of `RPRT -1`. This is wave 1's
  Xiegu declared-level gate (`21a131e`).
- **Icom LAN, verdict unchanged:** on the IC-9700 our frequency read, set and read are now
  `25 00`, `25 00 <f>`, `25 00`, the frames Hamlib sends, instead of `07 00` / `03` / `05 <f>` /
  `07 00` / `03`. Hamlib also reads `16 59`, `16 5A` and `14 0C`.
- **Diff audit (counts only):** 16 more MATCH, 19 fewer SET-DIFF, 1 fewer VALUE-DIFF and 4 more
  OURS-ERROR than the earlier run. With no per-row record of that run, the rows behind these
  counts cannot be named; this run's JSON is not committed either (the audit is Markdown
  evidence, 44+ minutes, and its SIM-NO-REPLY rows move with timing). It took 85 minutes here.
- **Bridge:** only the dummy rig's random `STRENGTH` values and the version strings differ.

## Hamlib caps between `814b01163` and `ba5c3640c`

The seven upstream commits touch only `src/` (cache, VFO selection, streams) and tests; no backend
file. For every one of the 137 catalog radios, `rigctl -m <model> -u` prints the same output from
both builds apart from the version line, so the Get level / Set level lists (with their ranges),
the filter lists and every other declared capability are unchanged.
`Scripts/generate-hamlib-filter-manifest.py` against the new build rewrites only the revision in
the header of `HamlibFilterManifest.swift`.

## Targeted measurements

Captured with `rigctl -vvvvv` against `simic9100` / `simic910`, and against a small CI-V fake that
answers the reads the Icom mode path needs (the simulators do not answer `1A 06`, so `X` fails
there before it sends anything). Bytes below leave out `03` frequency reads.

### IC-9100 (`-m 3068`) and IC-910H (`-m 3044`): `I` and `X`

Our side is `HamlibDiffClient` (the bridge) against the same fake, after `V Main` / `V Sub` and
`S 1 VFOB` / `S 1 VFOA`. The IC-910H gives the same `V`, `I` and `S` frames on both sides
(Hamlib reads satmode with `1A 07` where the IC-9100 uses `16 5A`). Its `X USB 2400` differs
only in the mode frames: Hamlib sends `06 01` (no filter byte) and `1A 03 28` with no `1A 06`;
we send `06 01 01` with no `1A 06`. The IC-9100 bytes are identical from the `814b01163` and
`ba5c3640c` builds.

| Selected, split on | Command | Hamlib `ba5c3640c` | SwiftRigControl `5a6de7f` |
| --- | --- | --- | --- |
| Main | `V Main` | `07 00` (Main maps to VFO A) | `07 D0` |
| Sub | `V Sub` | `07 01` (Sub maps to VFO B) | `07 D1` |
| Main | `I 14100000` | `07 01`, `16 5A`, `07 01`, `05 00 00 10 14 00`, `07 00`, `07 00` | `0F`, `07 01`, `05 00 00 10 14 00`, `07 00` |
| Sub | `I 14100000` | `07 00`, `16 5A`, `07 00`, `05 00 00 10 14 00`, `07 01`, `07 01` | `0F`, `07 D0`, `05 00 00 10 14 00`, `07 D1` |
| Main | `X USB 2400` | `07 00`, `16 5A`, `0F 00`, `07 01`, `16 5A`, `07 00`, `04`, `1A 03`, `1A 06`, `06 01 02`, `1A 03 28`, `1A 06 00 00`, `1A 03 28`, `07 00` ×3, `16 5A`, `0F 01` | `07 01`, `06 01 01`, `1A 06 00 00`, `07 00` |
| Sub | `X USB 2400` | the same up to `1A 03 28`, `07 00`, then `RPRT -1` (invalid parameter) | `07 D0`, `06 01 01`, `1A 06 00 00`, `07 D1` |
| Sub | `S 1 VFOA` | `16 5A`, `0F 01`, `RPRT 0` | `RPRT -11`, nothing sent |

With split off, `I` first turns split on (`0F 01`, `rig.c:5421-5434`). We read the split state (`0F`) first and turn it on the same way when it is off.

- `I` with Main selected: the frames that change the radio match.
- `I` with Sub selected: the divergence already stated in
  `IcomCIVProtocol+SplitFrequency.swift` and pinned by `IcomSplitFrequencyTests`, measured.
- `X` with Main selected: Hamlib writes the transmit mode to VFO A, the receive VFO.
  `rig_set_split_mode` turns split off before calling the backend (`rig.c:5962`), so
  `icom_get_split_vfos_from_snapshot` returns rx = tx = the current VFO (`icom.c:5964-5966`), and
  `icom_set_split_mode` selects A (`icom.c:6459`) and sets the mode there. We set it on VFO B,
  which is what `icom_set_split_mode` does with split on. Hamlib's result looks like an upstream
  bug; ours is the intended behaviour, but it is a divergence and is not yet written down in the
  source.
- `V Main` / `V Sub` (and `V VFOA` / `V VFOB`): Hamlib selects VFO A / B (`07 00` / `07 01`;
  `rig_set_vfo` maps Main and Sub to A and B on these radios, `rig.c:4136`, `misc.c:2252-2292`,
  sent by `ic9700_set_vfo`). We select the bands (`07 D0` / `07 D1`). Not new, but not stated
  anywhere as a divergence.
- The mode in `X USB 2400` (and in `M USB 2400`, which gives the same frames outside split):
  Hamlib picks the filter from the passband, `06 01 02` (FIL2), then sets the filter width
  `1A 03 28`; `M USB 0` sends `06 01` with no filter byte. We send `06 01 01` for both. No
  harness covers the IC-9100's mode frames (it is not in `hamlib-diff-audit.py`'s radio list).
- `S 1 VFOA` with Sub selected: Hamlib turns split on; our bridge refuses it with `RPRT -11`.

### Ten-Tec Eagle (`-m 16013`): `l RF` / `L RF`

Hamlib declares RF in `has_get_level` but not in `has_set_level` (`TT599_LEVELS|RIG_LEVEL_RF`
and `RIG_LEVEL_SET(TT599_LEVELS)`, `rigs/tentec/orion.h:456-457`, unchanged since 2011).
`rigctl -u` lists RF under Get level only. `l RF` sends `?RMG` (`orion.c:1632`; `simorion` does
not answer it), and `L RF 0.5` answers `Feature not available`. Our Orion protocol reads `?RMG`
and refuses the set, so the wire behaviour matches. The wave-1 note that our `l RF` goes beyond
Hamlib is wrong: Hamlib declares it. Where it came from: `hamlib-coverage.py` files a level that
can be read but not set under `meter`, not `level_get`, and
`generate-hamlib-level-manifest.py` reads only `level_get`, so `HamlibLevelManifest` leaves RF
out of the Eagle's get set. The same applies to 13 other catalog radios, mostly Yaesu
`RFPOWER` and `MICGAIN`/`COMP` meters, so changing the generator needs a decision.

### Level masks against `814b01163`

No catalog radio's Get level or Set level line changed (see above).

## Not measured

- Nothing here runs against a real radio.
- The reference build measured is a fresh clone of the local Hamlib clone at `ba5c3640c`, built
  in the worktree the run came from (`.claude/worktrees/<agent>/.build/HamlibParityReference`,
  gitignored). The in-tree one in the main working copy is still at `814b01163`: the worktree
  sandbox would not run git there. Rebuild it with the steps in
  [HAMLIB_PARITY_WORKFLOW](HAMLIB_PARITY_WORKFLOW.md#rebuilding-the-reference-at-a-given-commit).
- The Swift side ran from a `git archive` export of `5a6de7f` (see the workflow doc's worktree
  note), byte-identical to the commit.
