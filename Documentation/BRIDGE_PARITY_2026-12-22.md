# rigctld bridge parity — 2026-12-22

Closes the five rigctld bridge gaps left open in the 2026-12-22 digest triage
([PARITY_STATUS_2026-12-22](PARITY_STATUS_2026-12-22.md)). Measured Hamlib
revision: upstream master `814b01163` (`rigctl --version`:
`Hamlib 5.0.0~git 2026-12-19T20:56:29Z SHA=814b01163`). Line numbers below
are at that revision. Evidence:
[HAMLIB_BRIDGE_DIFF_2026-12-22.json](HAMLIB_BRIDGE_DIFF_2026-12-22.json),
produced by `Scripts/hamlib-bridge-diff.py` (`rigctld -m 1` against
`RigctldEmulator -r DUMMY`).

## Harness

The harness now keeps interior blank lines (it used to drop them, which
scored the old `get_vfo_list` `\n\n` as a match) and compares `dump_caps`
mode lists sorted. Six rows were added: `\get_mode_bandwidths USB`, `w FE`
and `W FE 1`, each plain and with `+`. The emulator now runs with
`--allow-raw`, because the library refuses `w`/`W` by default (see below);
without it the four `w`/`W` rows answer `RPRT -11` (`+W FE 1` gives
`send_cmd_rx: FE 1` then `RPRT -11`) and would score as capability rows.

| Outcome | 2026-12-02 / branch start (122 rows) | After (128 rows) |
| --- | ---: | ---: |
| Identical framing | 76 | 82 |
| Same framing; Swift dummy lacks the feature (`RPRT -11`) | 44 | 42 |
| Different framing | 2 | 4 |

Counting blank lines did not change any verdict at the branch start. The
six new rows all match. Remaining differences:

- `1` / `+1` (`dump_caps`): unchanged. We print our own capability summary,
  not Hamlib's full caps dump; clients use `dump_state`.
- `\get_modes` / `+\get_modes`: was `RPRT -11`, now implemented. Each line
  is framed the same (`Modes:` list, `Bandwidths:`, one
  `\t<MODE>\tNormal: ...` line per mode), but Hamlib's dummy has 9 modes and
  ours has 30, so the line counts differ. A value difference, not a framing
  one.

The 42 capability rows are features the in-memory Dummy radio does not model
(tuning step, repeater, tones, antenna, VFO operations, DCD) plus
`get_rig_info` and `hamlib_version`.

## What changed

- **Send timeout.** rigctld sets `SO_SNDTIMEO` to
  `RIGCTLD_SEND_TIMEOUT_SECONDS` (2 s, `tests/rigctld_client.h:18`) on each
  client socket (`rigctld.c:1430-1433`, `rigctld_client.c:459-490`) and
  closes the connection when a reply cannot be delivered
  (`rigctld.c:1650-1656`). The bridge now cancels a client connection whose
  reply has waited 2 s (`RigControlServer.clientSendTimeout`). Before, a
  client that stopped reading held its session task indefinitely.
- **Parse-error header.** A prefixed line that fails to parse still prints
  `name: args<sep>` before `RPRT -1` (`rigctl_parse.c:2680-2723`). Checked
  against `rigctld -m 1`; the header cases are byte-identical.
- **`set_channel` prompts.** In extended mode the header is sent first and
  each field prompted (`rigctl_prepare_channel`, `rigctl_parse.c:1237-1505`,
  flushed by `rigctl_prompt_stream`, 1512-1530); the first value that fails
  to parse ends the command (`CHECK_PREPARED_ARG`, 1229) with `RPRT -1`.
  Default mode prints nothing until the final `RPRT`.
- **`get_modes` / `get_mode_bandwidths`** (`rigctl_parse.c:3509-3633`, Hamlib
  `11a3d065b`). Mode names from Hamlib's `mode_str` table (`misc.c:461-516`),
  frequencies through `sprintf_freq` (`misc.c:388`). Normal is the radio's
  default passband; Narrow and Wide are 0 because RadioDefinition has no
  filter table (Hamlib's `rig_passband_narrow/wide`, `rig.c:3852-3990`, read
  the backend filter list).
- **`w` / `W` raw passthrough** (`send_cmd`, `rigctl_parse.c:5882-6483`,
  Hamlib `765904d4a`). **Off by default, a deliberate divergence** (owner
  decision, 2026-12-23): Hamlib's `test_list` exposes both to every client
  (`rigctl_parse.c:434-435`, `doc/man1/rigctld.1:1678-1700`) with no option
  to turn them off. The bridge answers `RPRT -11` and writes nothing unless
  the app passes `RigControlServer(allowsRawCommands: true)`. The reasons:
  raw bytes can key the transmitter without the library's PTT tracking
  seeing it, and our listener binds every interface by default. When
  enabled, the port follows Hamlib:
  Icom hex input with `FD` appended and replies collected for the controller
  address (`icom_collect_replies`, 6026-6083), Kenwood/Yaesu NUL after each
  `;` reply, CR for other text radios, hex output when a reply contains a
  byte above 0x7F, `W` byte counts and terminators, the dummy rig's echo
  (6098-6100). Divergence: reads stop after 64 replies, where Hamlib loops
  until a read times out.

## Verification

- `w`/`W`: 18 probes byte-identical with `rigctld -m 1`. On the IC-7300
  simulator, `rigctld -m 3073` and `RigctldEmulator -r IC-7300` frame
  identically (only the frequency value differs). Kenwood framing matches
  `rigctld -m 2031` (TS-590S) on its simulator; Hamlib's K2 backend did not
  answer the Elecraft simulator, so the TS-590 stood in.
- `set_channel`: socket tests against the emulator for prompts, early stop
  and default-mode silence.
- Send timeout: a socket test with a client that never reads is
  disconnected; the same test with a 1000 s timeout fails.
- `swift test --parallel` passes. Mock- and harness-tested only; no hardware
  run.
