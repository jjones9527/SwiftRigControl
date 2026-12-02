# rigctld bridge parity — 2026-12-02

Completion-plan Milestone 2. Reference: Hamlib upstream master `49d0aeb`
(`rigctld -m 1`, the dummy rig). Evidence:
[HAMLIB_BRIDGE_DIFF_2026-12-02.json](HAMLIB_BRIDGE_DIFF_2026-12-02.json),
produced by `Scripts/hamlib-bridge-diff.py` against `RigctldEmulator -r DUMMY`.

The harness sends 61 commands, each plain and with the `+` extended prefix,
to both daemons and compares reply *shape*: line count, `RPRT` lines and
extended labels. Values are masked because the two dummy rigs differ.

| Outcome | Before (main, 2026-12-01) | After |
| --- | ---: | ---: |
| Identical framing | 16 | 76 |
| Same framing; Swift dummy lacks the feature (`RPRT -11`) | — | 44 |
| Different framing | 106 | 2 |

The two remaining differences are `1` / `+1` (`dump_caps`): we print our own
capability summary rather than Hamlib's full caps dump. Clients use
`dump_state` for capabilities; `dump_caps` content parity is tracked as a
follow-up. The 44 capability rows include commands recognised but not yet
implemented (`get_rig_info`, `get_modes`, `hamlib_version`, `dump_conf`) and
features the in-memory Dummy radio does not model (tuning step, repeater,
tones, antenna, VFO operations, DCD).

## What changed

- **Default-mode framing** (rigctl_parse.c:2757-2777). Getters print only
  their values; `RPRT 0` follows only commands without output arguments;
  `chk_vfo` never prints `RPRT`. We used to append `RPRT 0` to every getter,
  which strict clients would read as the next command's reply.
- **Per-command extended prefix** (rigctl_parse.c:1556-1590, 2587-2631). `+`
  (newline) and the punctuation separators `;` `|` `,` produce Hamlib's
  `name:[ VFO][ args]` header, `Label: value` lines and `RPRT <n>`. These
  returned `RPRT -1` before.
- **`vfo_opt` per connection** (rigctld.c:1286). `\chk_vfo` answers 0 by
  default, as rigctld does without `-o`; `\set_vfo_opt` changes only that
  connection; `RigControlServer(vfoMode: true)` mirrors `rigctld -o`. We used
  to answer 1, which forced every Hamlib client into VFO-argument mode.
- **`get_vfo`** reads the radio (Kenwood `IF`/`CB`, Yaesu `VS`, TM-D710 `BC`)
  or returns the last `set_vfo`, as `rig_get_vfo` does. It always said `VFOA`.
- **VFO targeting.** Untargeted frequency/mode commands act on the selected
  VFO (they always used VFO A). A VFO token reaches frequency and mode;
  levels, functions and RIT/XIT return `RIG_ENTARGET` (-12) for a target other
  than the current VFO; `G VFOB UP` steps VFO B on the K3/K3S.
- **dump_state masks.** Function and level masks are built from the radio's
  protocol traits and capabilities. The fixed function mask (`0x1000`) made
  Hamlib clients refuse NB, NR, VOX and every other function client-side.
- **Commands.** Added `_`, `1`, `K`/`k`, `\get_vfo_info`, `\get_vfo_list`,
  `\client_version`, `\set_vfo_opt`; `A`/`a` answer `RPRT -18` (deprecated) as
  Hamlib does; 50 further Hamlib names are recognised and answered `RPRT -11`
  (memory, parameters and clock: Milestones 4-5; raw passthrough deliberately
  not exposed; streaming: Milestone 7).

## Verified with Hamlib's own client

`rigctl -m 2` against the emulator, in default and `-o` modes: frequency,
mode, VFO set/get, split, PTT, RF power, AF, RIT, NB on/off and VFO-mode
`f VFOA` / `m VFOA` all round-trip. Functions and meters the radio does not
advertise are now refused by the client itself, as against real rigctld.

## Split differential re-run

`Scripts/hamlib-split-diff.py`: 37 match, 4 match through a different
documented query, 7 value differences, unchanged from the
[2026-11-30 report](SPLIT_DIFFERENTIAL_2026-11-30.md). Four are the
manufacturer-backed TS-480 FR/FT readings. The three TS-940S/TS-450S/TS-690S
"RX B, split off" rows are now resolved as an **intentional difference**:
Hamlib reports `VFOA` from its cached current VFO (a fresh handle defaults to
A), while the radio's `IF` reports receive B. With split off TX equals RX, so
Swift's `VFOB` is the physically consistent answer.

## Other split decisions

- TS-950S/SDX: `hasSplit` is now false. `ts950.c` registers no split hooks,
  so Hamlib's `rig_set_split_vfo` returns `RIG_ENAVAIL`; the old legacy `FT`
  path had no backend or manufacturer evidence.
- Memory-mode split routing stays unsupported: the `VFO` type has no memory
  case. Revisit with memory channels (Milestone 5).
- rigctld `I` enables split first when it is off on every radio, as
  `rig_set_split_freq` does (rig.c:4908-4925).
- Icom split mode: `26 01` on Hamlib's targetable models, `XCHG` swap or
  select-and-restore elsewhere (icom_set_split_mode).

## Reproduce

```sh
(cd Tools/SwiftRigControlTools && swift build --product RigctldEmulator --product HamlibDiffClient)
HAMLIB_BUILD="$PWD/.build/HamlibParityReference" python3 Scripts/hamlib-bridge-diff.py --json /tmp/bridge.json
HAMLIB_BUILD="$PWD/.build/HamlibParityReference" python3 Scripts/hamlib-split-diff.py --json /tmp/split.json
```
