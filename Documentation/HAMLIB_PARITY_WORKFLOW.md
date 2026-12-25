# Hamlib parity runs

SwiftRigControl tracks Hamlib upstream master (see "Tracking upstream" in `CLAUDE.md`). The
differential harnesses in `Scripts/hamlib-*-diff.py` measure the library against a Hamlib
build. They run by hand before parity work, and weekly in CI.

## The scheduled workflow

[`.github/workflows/hamlib-parity.yml`](../.github/workflows/hamlib-parity.yml) runs every
Monday at 15:00 UTC, three hours after the [upstream watch](../.github/workflows/hamlib-watch.yml)
opens its digest. It can also be started by hand (Actions > Hamlib parity > Run workflow) with
any Hamlib branch, tag or full commit SHA, and on any branch (`gh workflow run hamlib-parity.yml
--ref <branch>`). It does not run on pull requests: a run holds a macOS runner for about an
hour, which starved the required CI check of runners.

On a macOS runner it:

1. resolves the Hamlib ref to a commit, and restores the Hamlib build cached for that commit;
   on a cache miss it clones that commit, runs `bootstrap` and `configure` in-tree with the same
   flags as `.build/HamlibParityReference`, builds it, and builds the simulators
   (`make -C simulators check`);
2. builds `HamlibDiffClient`, `RigctldEmulator` and the test bundle (which hosts the Icom LAN
   fake radio), with the SwiftPM `.build` directories cached;
3. runs these harnesses, each with a time limit, writing `parity-run/<kind>.json`:
   `bridge-diff`, `bridge-connection-diff`, `icom-lan-diff`, `trusdx-diff`, `level-diff`,
   `parameter-diff`, `receiver-diff`, `split-diff`, `kenwood-antenna-diff`,
   `yaesu-antenna-diff`, `smartsdr-diff` and `serial-audit` (serial line settings against
   Hamlib's `rig_caps`);
4. compares each JSON with the newest committed baseline of the same kind
   ([`Scripts/hamlib-parity-compare.py`](../Scripts/hamlib-parity-compare.py)), and writes the
   comparison and the `rigctl --version` SHA to the job summary;
5. uploads the JSON, the logs and the comparison as the `hamlib-parity` artifact.

A cold run (nothing cached) took 58 minutes on 2026-12-22: about 2 to build Hamlib, 3 to build
the Swift tools and 53 for the harnesses, of which `level-diff` is 25 and `parameter-diff` 9.

Left out: `hamlib-diff-audit.py` (every radio against every simulator; 44 minutes on a laptop
by itself, and its evidence is Markdown), `hamlib-coverage.py` and `hamlib-refused-rows.py`
(inventories of what the library implements rather than Hamlib-versus-us verdicts;
refused-rows takes a coverage run as input), the declaration audits without per-row verdicts
(`hamlib-caps-sync.py`, `hamlib-antenna-catalog.py`) and the helpers the harnesses call
(`hamlib-set-matrix.py`, `hamlib-wire-capture.py`, `hamlib-meter-cal.py`). None of the
harnesses needs hardware.

## The upstream watch and release branches

The [upstream watch](../.github/workflows/hamlib-watch.yml) runs `Scripts/hamlib-diff.sh` and opens
a digest issue. Besides master it follows the newest `Hamlib-X.Y` branch (found with
`git ls-remote`, version-sorted, fetched at depth 500):

- **Release-branch only** lists `git cherry origin/master origin/Hamlib-X.Y <marker>` commits that
  master has no counterpart for. Commits whose subject also appears on master (adapted
  backports) and NEWS, `configure.ac` or version-bump-only commits are dropped, and the
  `HAMLIB_WATCH.md` path filter applies. Most of the branch is backports, so this is a safety net.
- **Tags** now include release tags on the branch (4.7.0, 4.7.1), which are not reachable from master.
- **New branch**: a `Hamlib-X.Y` newer than the stored marker is flagged as actionable.
- **Second marker**: the digest issue ends with `<!-- hamlib-watermark: <master sha> -->` and
  `<!-- hamlib-watermark-Hamlib-X.Y: <branch sha> -->`. The workflow restores both; without a
  branch marker the script starts at the merge-base with master (or 30 days ago if shallow
  history hides it).

`Scripts/test-hamlib-release-branch-watch.sh` checks this against a local fixture repository.

## Reading the result

`hamlib-parity-compare.py` reports, per harness, rows whose verdict changed (for example
`MATCH` to `DIFF`), rows that are new in the run, and rows missing from it (a simulator that no
longer starts drops its radio's rows). A harness with no committed baseline is tallied and
listed as such.

- **Verdict changes never fail the job.** It fails only when Hamlib or the Swift tools do not
  build, or a harness crashes, times out or writes no JSON.
- **On the schedule or a manual run** (not with `dry-run`), any
  difference opens an issue labelled `hamlib-parity`, or updates the one already open.
  Nothing changed means no issue.

For each change, find out which side moved (the upstream digest from the same morning lists
Hamlib's commits), fix or document it, and commit a new dated baseline once the verdicts are
understood. That closes the loop: the next run compares against it.

## Baselines

Baselines are the dated JSON files under `Documentation/`. The newest date wins.

| Harness | Baseline name |
| --- | --- |
| `hamlib-level-diff.py` | `HAMLIB_LEVELS_<date>.json` |
| `hamlib-parameter-diff.py` | `HAMLIB_PARAMETERS_GET_<date>.json` |
| `hamlib-bridge-diff.py` | `HAMLIB_BRIDGE_DIFF_<date>.json` |
| `hamlib-bridge-connection-diff.py` | `HAMLIB_BRIDGE_CONNECTION_<date>.json` |
| `hamlib-icom-lan-diff.py` | `HAMLIB_ICOM_LAN_<date>.json` |
| `hamlib-trusdx-diff.py` | `HAMLIB_TRUSDX_DIFF_<date>.json` |
| `hamlib-receiver-diff.py` | `HAMLIB_RECEIVER_DIFF_<date>.json` |
| `hamlib-split-diff.py` | `HAMLIB_SPLIT_DIFF_<date>.json` |
| `hamlib-kenwood-antenna-diff.py` | `HAMLIB_KENWOOD_ANTENNA_<date>.json` |
| `hamlib-yaesu-antenna-diff.py` | `HAMLIB_YAESU_ANTENNA_<date>.json` |
| `hamlib-smartsdr-diff.py` | `HAMLIB_SMARTSDR_DIFF_<date>.json` |
| `hamlib-serial-audit.py` | `HAMLIB_SERIAL_AUDIT_<date>.json` |
| `hamlib-diff-audit.py --rows-json` | `HAMLIB_DIFF_AUDIT_ROWS_<date>.json` (by hand; not in the workflow) |

To refresh one, download the run's artifact and copy `parity-run/<kind>.json` to the dated name
(the date the run measured, and the Hamlib SHA in the commit message).

## Running it locally

The same steps by hand, against the local reference build:

```sh
git -C ~/Developer/hamlib pull
# rebuild .build/HamlibParityReference from the same commit, then:
make -C .build/HamlibParityReference/simulators check
(cd Tools/SwiftRigControlTools && swift build --product HamlibDiffClient \
   && swift build --product RigctldEmulator)
swift build --build-tests
export HAMLIB_BUILD=$PWD/.build/HamlibParityReference
mkdir -p parity-run
python3 Scripts/hamlib-level-diff.py --json parity-run/level-diff.json
python3 Scripts/hamlib-trusdx-diff.py parity-run/trusdx-diff.json   # positional path
python3 Scripts/hamlib-parity-compare.py --run-dir parity-run
```

### Rebuilding the reference at a given commit

`.build/HamlibParityReference` is its own Hamlib git checkout, configured in-tree with the flags
the workflow uses (`HAMLIB_CONFIGURE` in `hamlib-parity.yml`). To move it to the commit of the
source clone without touching the network:

```sh
REF=.build/HamlibParityReference
SHA=$(git -C ~/Developer/hamlib rev-parse HEAD)
git -C "$REF" fetch ~/Developer/hamlib "$SHA"     # or clone it fresh: git clone ~/Developer/hamlib "$REF"
git -C "$REF" checkout -q "$SHA"
(cd "$REF" && ./bootstrap && ./configure --disable-shared --enable-static \
   --without-cxx-binding --disable-winradio --without-libusb --without-readline \
   --without-xml-support --without-python-binding \
   && make -j"$(sysctl -n hw.ncpu)" && make -j"$(sysctl -n hw.ncpu)" -C simulators check)
"$REF/tests/rigctl" --version        # must report SHA=<the first 9 characters of $SHA>
```

`make -C simulators check` builds every simulator; building one at a time leaves the rest
missing (the in-tree reference at `814b01163` had 26 of them, without `simic9100` or `simic910`).

### Running from a git worktree

`Tools/SwiftRigControlTools` depends on the library as `.package(path: "../..")` and names it
`SwiftRigControl`, and SwiftPM takes a path package's identity from its directory name. In a
worktree (`.claude/worktrees/<name>`) the Tools build fails with `unknown package
'SwiftRigControl'`. Export the commit to a directory with that name and run the harnesses there:

```sh
mkdir -p /tmp/parity/SwiftRigControl
git archive HEAD | tar -x -C /tmp/parity/SwiftRigControl
cd /tmp/parity/SwiftRigControl   # build the tools and run the loop from here
```

The harnesses find `HamlibDiffClient` and `RigctldEmulator` relative to the script's directory,
so they use the exported build. `HAMLIB_BUILD` can stay pointed at the worktree's reference.
To run every harness the workflow runs, copy the `Run harnesses` loop from `hamlib-parity.yml`
(the same names, exit codes and time limits).

### The diff audit's per-row file

`hamlib-diff-audit.py` runs by hand (every radio against every simulator takes over an hour).
Its `--json` and `--markdown` outputs are grouped per radio, so a row that moved between two
runs could not be named. `--rows-json <path>` also writes one row per radio and command in the
baseline shape the other harnesses use: `{"reference": <SHA>, "version": <rigctl --version>,
"results": [...]}`, each row carrying `radio`, `hamlib_model`, `simulator`, `command`, `status`
and the compared bytes and values. A command the plan sends twice for one radio gets a `case`
(`"2"`, `"3"`, ...) from its second occurrence, so every row has its own key.

```sh
python3 Scripts/hamlib-diff-audit.py --radio "Xiegu G90" --rows-json parity-run/diff-audit.json
python3 Scripts/hamlib-parity-compare.py --run-dir parity-run   # against HAMLIB_DIFF_AUDIT_ROWS_<date>.json
```

`hamlib-parity-compare.py` maps the `diff-audit` kind to `HAMLIB_DIFF_AUDIT_ROWS`; until a dated
baseline is committed it reports the run's tally only. Compare runs of the same radio set: a
`--radio` run lists every other radio's rows as missing.
