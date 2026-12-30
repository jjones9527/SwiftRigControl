# CLAUDE.md

Guidance for Claude Code (and human contributors) working in this repository.

---

## Project mission

SwiftRigControl is a native Swift 6 library that provides amateur-radio CAT
control for macOS applications. The north star is to **meet or exceed the
practical capabilities of Hamlib / rigctld** for the radios we support, while
presenting a modern, type-safe, actor-based API that feels native to Swift
developers.

Hamlib (`https://hamlib.github.io/`) and `rigctld` are the de-facto standards
for radio control. They are battle-tested across hundreds of radios and
decades of operator use. Treat them as a **reference implementation and
sanity check** — when in doubt about protocol framing, response parsing,
mode codes, or radio quirks, cross-check against Hamlib's C source before
shipping. Note divergences explicitly in code comments with a brief reason.

### Local Hamlib reference

A shallow clone of Hamlib lives at `~/Developer/hamlib` (outside this
repo). Use it for grep, read, and cross-reference without web fetches:

```
~/Developer/hamlib/rigs/icom/        Icom CI-V family
  icom.c                              Common Icom code (frame, set_mode, etc.)
  ic7100.c, ic7600.c                  Per-model files
  ic9100.c                            Also covers IC-9700 (shared CI-V family)
  ic7300.c                            Also references IC-9700
  frame.c                             CI-V framing helpers
~/Developer/hamlib/rigs/kenwood/     Kenwood + Elecraft (K-series uses
                                      Kenwood-derived text protocol)
~/Developer/hamlib/rigs/yaesu/       Yaesu CAT family
~/Developer/hamlib/rigs/tentec/      Ten-Tec
~/Developer/hamlib/rigs/dummy/       Generic in-memory dummy rig (Model 1)
~/Developer/hamlib/tests/            rigctl, rigctld, test programs
```

To refresh it: `git -C ~/Developer/hamlib pull`. If it isn't present,
clone with `git clone --depth=1 https://github.com/Hamlib/Hamlib.git
~/Developer/hamlib` (~21 MB shallow).

When citing Hamlib precedent in commit messages or code comments,
quote the file and line (e.g. "matches `ic7600.c:842`"), not just
"Hamlib does it this way."

### Tracking upstream (no pinned revision)

We **track Hamlib upstream master**; we do not pin a revision. Modern
radios get fixes upstream first, and parity means parity with current
Hamlib. Before parity work:

1. `git -C ~/Developer/hamlib pull` (the clone tracks `origin/master`).
2. Rebuild the reference build used by the differential harnesses
   (`HAMLIB_BUILD`, usually `.build/HamlibParityReference` — a separate
   git checkout configured in-tree) from the same upstream commit.
3. Run the harnesses. They accept any revision, record the `SHA=` that
   `rigctl --version` reports, and warn if the source checkout is ahead
   of the build (`Scripts/hamlib-diff-audit.py::reference_revision`).

Dated evidence documents record the revision they were measured
against (e.g. "Measured Hamlib revision: upstream master `49d0aeb…`").
Treat that as a measurement record, not a pin: when upstream changes
a backend we depend on, re-measure and publish new evidence rather than
holding the old revision. Line numbers cited from an older revision
may drift; cite the revision alongside them. The weekly
`hamlib-watch.yml` workflow opens a digest issue for upstream changes, on
master and on the newest `Hamlib-X.Y` release branch and its tags.

---

## Current release

The shipped version is **v1.7.0** (git tag, 2026-12-30), benched on 2026-12-25 on the
IC-7100, IC-7600, IC-9700 (USB and LAN), K2, ID-51A Plus and TH-D72A, with operator retests on
2026-12-30 on all but the K2 (the IC-9700 LAN cable pull was not run). Everything else since
v1.2.17 is mock-, fixture- or simulator-tested only. For what
shipped when, see `CHANGELOG.md` (the release record) and
`Documentation/Development/RELEASE_HISTORY_NOTES.md` (per-release narrative and lessons). Don't
read either whole: grep, or ask the `scout` agent. Work merged to `main` since the tag is under
`[Unreleased]` in `CHANGELOG.md` (the next release).

Rule: **`CHANGELOG.md` heading versions must match the git tag they ship under.**

### Versioning policy

Patch releases (`v1.1.x`) are for bug fixes and safety fixes with
no public API change beyond additive, source-compatible additions.
Minor releases (`v1.y.0`) add new radios, new commands, or new
optional API. Every breaking removal is still gated by a formal
`@available(*, deprecated)` marker that lives in at least one
release before the deletion.

Reserve a major-version bump (v2.0.0) for *genuinely scope-
changing* API rewrites — splitting `CATProtocol` into capability
traits (Phase 5), reworking `RadioDefinition` into a discriminated
type, or anything that requires a non-trivial migration even for
code that never relied on a deprecated symbol. When that day
comes, ship a v2.0.0-alpha first.

---

## Architecture at a glance

```
Sources/RigControl/
  Core/                CATProtocol + Supports* capability traits, RadioDefinition
                       (incl. ConnectionType), vendor catalogs (allRadios)
  Models/              Mode, VFO, RigCapabilities, RigError, capability DBs
  Protocols/
    Icom/              IcomCIVProtocol + CIVCommandSet implementations
    Elecraft/          ElecraftProtocol (text-based)
    Yaesu/             YaesuCATProtocol (newcat text) + binary-CAT adapters
                       (FT-100, FT-847, FT-1000MP, portable FT-817 family)
    Kenwood/           KenwoodProtocol, THD72Protocol, TH/TM families, and the
                       Kenwood-derived Flex, QRP Labs, Hamgeek, DL2MAN models
    Xiegu/             Xiegu models (CI-V compatible)
    TenTec/            Orion + Legacy
    FlexSmartSDR/      Native SmartSDR TCP API
    Dummy/             In-memory dummy radio (Hamlib Model 1 equivalent)
  RigController/       Public facade actor + per-feature extensions
  Transport/           SerialTransport protocol + IOKitSerialPort, TCP,
                       Icom LAN (IcomLAN/), MockSerialTransport
  Network/             rigctld-compatible TCP server + command handler
  Discovery/           Serial-port and Flex network discovery
  Events/              RigStateEvent stream
  Cache/               RadioStateCache (TTL-based)
  Utilities/           BCDEncoding, calibration tables, etc.

Sources/RigControlXPC/  XPC client/server for Mac App Store sandboxed apps
                        (experimental, unsupported; see README)
Sources/RigControlHelper/ XPC helper executable

Tests/RigControlTests/ Unit, protocol (MockTransport), and hardware suites

Tools/SwiftRigControlTools/  Separate SwiftPM project — NOT pulled by
                             library consumers. Contains:
  HardwareValidation/        Per-radio smoke tests (real hardware)
  InteractiveValidators/     stdin-driven manual validators
  Debugging/                 Vendor- and command-specific debug tools
```

**Two equally important consumers:** third-party Swift apps integrating
rig control, and the project author's own apps. Design accordingly —
keep the public API small, type-safe, and well-documented; keep
extension points (capabilities, command sets, observers) accessible.

---

## Swift 6 guidance

- **Strict concurrency** is on (`swiftLanguageModes: [.v6]`). All warnings
  are treated as breakage — keep the build at zero warnings.
- **Actors over locks.** Anything with mutable state that is shared
  across tasks is an `actor`. `RigController`, `IcomCIVProtocol`,
  `IOKitSerialPort`, and `RadioStateCache` are already actors — follow
  the pattern.
- **`Sendable` everywhere it matters.** Public value types must be
  `Sendable`. Closures crossing actor boundaries must be `@Sendable`.
- **`async`/`await`, never callback APIs.** No `DispatchQueue` in
  new code. No completion handlers.
- **Structured concurrency.** Prefer `Task { }` only at API boundaries;
  inside the library, await directly.
- **No external dependencies at link time.** Zero runtime
  dependencies is a feature. The library, `RigControlXPC`, and
  `RigControlHelper` must not link any third-party package.

  **Build-time-only plugins are the one exception.** SPM plugins
  (e.g., Apple's `SwiftDocCPlugin`) provide commands like
  `swift package generate-documentation` without ever being linked
  into the products consumers ship. They cost downstream consumers
  one extra `git fetch` at resolve time and nothing else. Add such
  plugins only when they provide concrete CI / developer value —
  documentation generation, lint orchestration, etc. — and never
  when the same capability is achievable with a small in-repo
  script (see `Scripts/`).

---

## File size and organization

- **Soft cap: 500 lines per file.** Above that, split along the
  natural seam (a feature group, a radio family, a sub-protocol).
  The existing pattern is `RigController+Frequency.swift`,
  `IcomCIVProtocol+IFFilter.swift`, `RadioCapabilitiesDatabase+IcomLegacy.swift`.
- **One responsibility per file.** A file should answer the question
  "what does this do?" in one sentence.
- **Group by feature, not by type.** `RigController/` extensions
  group by *what the user does* (Frequency, Mode, PTT, DSP, Memory),
  not by abstract category.

---

## Documentation and comments

- **Every public symbol gets a DocC comment.** Triple-slash, with
  `- Parameter`, `- Returns`, `- Throws` where applicable. This is
  non-negotiable for library code.
- **Include a usage example** in DocC for any non-trivial public
  API (frequency, mode, PTT, DSP, memory, configure batch).
- **Explain the *why*, not the *what*, in inline comments.** Radio
  protocols are full of vendor quirks (echo behavior, filter bytes,
  data-mode encoding). Document the quirk and cite the manual or
  Hamlib source line that confirmed it.
- **How-to guides live in `Documentation/`** (setup, troubleshooting,
  migration, contributing). Keep `README.md` accurate (it is the first
  thing users see).
- **The DocC catalog is the API reference** (decided 2026-12-28):
  symbol comments plus articles in `Sources/RigControl/RigControl.docc/`.
  Usage examples and API tables go there, not in Markdown; do not
  rebuild a second API reference in `Documentation/` (`API_REFERENCE.md`
  only points to DocC). Guides link to DocC for symbols, and DocC's
  `Guides` article links back to the guides.

---

## Testing

- **Swift Testing framework** (`import Testing`, `@Test`, `#expect`)
  for all new tests. XCTest remains acceptable only in legacy files
  scheduled for migration.
- **Three test tiers:**
  - `Tests/RigControlTests/UnitTests/` — pure functions, encoding, parsing.
  - `Tests/RigControlTests/ProtocolTests/` — protocol behavior against
    `MockTransport` (no hardware needed).
  - `Tests/RigControlTests/HardwareTests/` — gated by env vars
    (`IC7600_SERIAL_PORT`, etc.); skipped automatically when absent.
- **Mock first, hardware second.** Every new protocol command needs
  a `MockTransport` test before it can claim to work.
- **No new tests in `Archived/`.** That tree is read-only legacy.

### Hardware verification policy

The README and ROADMAP advertise specific radios as "verified."
**A radio is only "verified" if at least one operation in each
major feature group (frequency, mode, PTT, signal strength) has
been exercised against the real hardware** and the result captured
in `Tools/SwiftRigControlTools/HardwareValidation/<Radio>Validator/`.

Currently verified on real hardware:
- Icom IC-7100, IC-7600, IC-9700, ID-51 (ID-51A Plus)
- Elecraft K2
- Kenwood TH-D72(A)

All other radios are **definition-only** — code paths exist and
should follow the manufacturer's manual + Hamlib precedent, but
behavior is not field-validated. When adding a radio, mark its
status honestly. Do not claim "supported" without a validator run.

---

## Working with radio protocols

- **Hamlib cross-check.** Before implementing a new command or
  debugging a quirk, look at the corresponding Hamlib source
  (`rigs/<vendor>/<model>.c`). Hamlib's comments often capture
  hard-won knowledge about vendor bugs.
- **Manufacturer manuals are authoritative.** The PDFs in the repo
  root (`IC-7100 CIV.pdf`, `KIO2 Pgmrs Ref rev E.pdf`) and
  `Icom CI-V Manuals/` are the primary source. They are gitignored
  (copyrighted), so they exist only in a local checkout, not in
  worktrees or clones.
- **Per-radio command sets.** Icom CI-V quirks live in
  `Protocols/Icom/CommandSets/<Model>CommandSet.swift`, conforming
  to `CIVCommandSet`. Add new radios by composing a command set,
  not by branching inside `IcomCIVProtocol`.
- **Capability flags gate behavior.** If a radio doesn't support
  a feature, set the capability to `false` and let the default
  `throw RigError.unsupportedOperation` fire. Do not silently no-op.
- **Echo handling.** Some Icom radios (IC-7100, IC-705) echo every
  command. The command set's `echoesCommands` flag drives the
  receive loop to skip the echo frame.
- **Data modes are a flag on the voice mode** on Icom (see
  `IcomCIVProtocol+Mode.swift`). DATA-USB is USB plus the DATA flag,
  set and read either in one `0x26 [vfo, mode, data, filter]` frame
  (IC-7300 / MK2) or with `0x06` then `0x1A 0x06 [data, filter]`
  (every other radio with Hamlib `data_mode_supported`). It is not a
  filter byte of `0x00` — that was the pre-v1.2.19 reading and it
  never matched real radios. Cross-check Hamlib's
  `icom.c::icom_set_mode` / `icom_get_mode` if extending.

---

## Platform and dependencies

- **macOS 14+ only.** No Linux, no iOS, no Windows. `IOKit` and
  `Darwin` are fair game.
- **Swift tools 6.2+**, Swift language mode `.v6`.
- **No third-party packages.** Foundation, IOKit, and Network only.

---

## Working with the rigctld bridge

`RigControlServer` + `RigctldCommandHandler` expose the library
over the Hamlib `rigctld` text protocol so existing tools
(WSJT-X, fldigi, JS8Call) can drive SwiftRigControl-backed apps.
When adding a new rigctld command:

1. Confirm Hamlib's behavior with `rigctld --help` and the
   protocol documentation under `Documentation/NETWORK_CONTROL.md`.
2. Match Hamlib's response format exactly — third-party clients
   parse responses byte-for-byte.
3. Add a parser test in `RigctldCommandParserTests` (when
   present) before wiring the handler.

---

## Common pitfalls

- **Don't call sync IOKit from an async function.** Wrap in the
  serial-port actor; the actor serialises access.
- **Don't widen `CATProtocol`** without checking whether the new
  method is actually universal across vendors. If only one
  vendor implements it, add it on the concrete actor and access
  via the `RigController.protocol` cast.
- **Don't claim Hamlib parity without checking.** If unsure
  whether a feature is in Hamlib, grep its source before
  asserting "we now match Hamlib."
- **Don't ship a new radio definition without a CHANGELOG entry**
  and an honest verification status.
- **Set `serialDefaults` on new radio factories.** `RadioDefinition`
  carries `serialDefaults: SerialDefaults` covering stop bits,
  parity, and hardware/software flow control. The default is
  `.standard` (8-N-1, no flow control) which is correct for Icom
  CI-V, Elecraft K3/KX-series, and modern Kenwood TS-480/890S — but
  wrong for Yaesu HF (which need 8-N-2 via `.yaesuHFDesktop` or
  `.yaesuHFPortable`) and desktop Kenwood TS-590/990S/2000 (which
  need `.kenwoodDesktop`). Cross-check Hamlib
  `rigs/<vendor>/<model>.c` `.serial_stop_bits` and
  `.serial_handshake` before shipping.

---

## Progress tracking

After every commit (or coherent batch of commits), update the relevant
progress-tracking documents so the project's stated state stays
synchronized with reality:

- **`ROADMAP.md`** — mark completed items, move work between phases as
  scope shifts, and add new items uncovered during the work. The
  roadmap is a living document, not a frozen plan.
- **`CHANGELOG.md`** — every user-visible change (new radio, new
  command, bug fix, breaking change, deprecation) gets an entry under
  the next-version heading. Follow Keep-a-Changelog conventions.
- **`README.md`** — update only when the public API, supported-radio
  list, or hardware-verification status changes.
- **`Documentation/`** — refresh the affected user guide if a public
  API or workflow changed.

The discipline: a feature is not "done" until the docs that advertise
it tell the truth. If you finish work and the roadmap still shows it
as pending, the work is not finished.

---

## Model routing and session handoff

- The main session defaults to the model in `.claude/settings.json`. Change it any time with `/model`.
- Delegate by kind of work, using the agents in `.claude/agents/`:
  - `mechanical` (Sonnet): steps already known - docs, changelogs, logs, config, applying a decided plan, running builds and tests.
  - `deep` (Opus): diagnosis and design - bugs that resisted one attempt, DSP/protocol/concurrency, architecture, review or licensing judgment.
  - `scout` (Haiku, read-only): lookups in large files; returns only the answer.
- End a session with `/handoff`; start the next with `/pickup`. The handoff file (`.claude/handoff/NEXT.md`) is not committed.

---

## Quick reference

| Task | Where |
| --- | --- |
| Add a new Icom radio | `Models/RadioCapabilitiesDatabase+Icom*.swift` + (if quirks) `Protocols/Icom/CommandSets/` |
| Add a new vendor protocol | New folder under `Protocols/<Vendor>/`, conform to `CATProtocol` |
| Add a new top-level operation | Extend `CATProtocol` + add default `throw unsupported` impl + extend `RigController` |
| Add a new rigctld command | `Network/RigctldCommandHandler.swift` + parser update |
| Add a hardware validator | `Tools/SwiftRigControlTools/HardwareValidation/<Radio>Validator/`, register in `Tools/SwiftRigControlTools/Package.swift` |
| Bump version | `CHANGELOG.md`, `ROADMAP.md`, README badges |

---

## Out of scope (do not propose)

- Linux, iOS, visionOS, Windows support
- Vintage / pre-CAT radios
- Rotator, amplifier, or DX-cluster integration
- Contest logging or QSO storage
- Adding non-Foundation dependencies

73 de VA3ZTF
