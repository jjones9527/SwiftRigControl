# Icom Radio Architectures and Test Requirements

## Executive Summary

SwiftRigControl's CI-V engine (`IcomCIVProtocol`) drives 52 Icom catalog
entries and the 3 Xiegu radios. Each radio's command set fixes three behaviours
that change what a command looks like on the wire and how a hardware test has
to drive the radio:

- its **VFO operation model** (`VFOOperationModel`, 4 models in use),
- whether mode commands carry a **filter byte** (`requiresModeFilter`),
- whether the radio **echoes** each command before answering (`echoesCommands`).

The tables below were read from the command set each `RadioDefinition`
builds (main, 2026-12-23). The code is authoritative: the enum is documented
in `Sources/RigControl/Protocols/Icom/IcomRadioTypes.swift`, the per-model
choices are in `Protocols/Icom/IcomModels*.swift` and
`Protocols/Icom/CommandSets/`, and the open questions about some
classifications are in [`VFO_MODEL_AUDIT.md`](../../VFO_MODEL_AUDIT.md).

## VFO Operation Models

### 1. Targetable (`.targetable`) — 9 radios
**Can directly target VFO A or VFO B with commands; DATA mode is set with
the `0x26` opcode where the command set supports it.**

IC-706, IC-706MKII, IC-706MKIIG, IC-7300, IC-7300MK2, IC-746, IC-746PRO,
IC-7700, IC-F8101

**Test requirements:**
- Use VFO `.a` and `.b` directly
- VFO select command (`0x07 0x00` / `0x07 0x01`) targets a specific VFO

### 2. Main/Sub (`.mainSub`) — 23 radios
**Dual-receiver (or dual-band) architecture using Main and Sub.**

IC-2730, IC-7400, IC-756, IC-756PRO, IC-756PROII, IC-756PROIII, IC-7600,
IC-7610, IC-7760, IC-7800, IC-7850, IC-7851, IC-820H, IC-905, IC-9100,
IC-910H, IC-970, IC-R30, ID-4100, ID-51, ID-5100, ID-52, ID-52 PLUS

**Test requirements:**
- Use `.main` and `.sub` (`.a` / `.b` fall back to Main / Sub)
- VFO codes: Main = `0xD0`, Sub = `0xD1`

### 3. Main/Sub with VFO A/B (`.mainSubDualVFO`) — IC-9700 only
**4-state model: Main and Sub receivers, each with its own VFO A/B.**

- `.main` / `.sub` select the receiver (`0xD0` / `0xD1`); `.a` / `.b` select
  the VFO on the selected receiver (`0x00` / `0x01`).
- VFO A/B frequency is read and written with `0x25` (selected/unselected
  VFO), as Hamlib does (`ic9700.c`, `x25x26_always`).
- See [IC9700_VFO_ARCHITECTURE.md](IC9700_VFO_ARCHITECTURE.md) and
  [MAIN_SUB_VFO_ANALYSIS.md](MAIN_SUB_VFO_ANALYSIS.md).

### 4. Current Only (`.currentOnly`) — 22 radios
**Operates on the currently selected VFO; switch first, then operate.**

IC ID-1, IC-7000, IC-703, IC-705, IC-7100, IC-718, IC-7200, IC-735, IC-7410,
IC-751, IC-92D, IC-R20, IC-R6, IC-R7100, IC-R75, IC-R8600, IC-R9500, IC-RX7,
ID-31, Xiegu G90, X6100, X6200

**Test requirements:**
- Switch VFO before operations (`0x07 0x00` or `0x07 0x01`)
- Operations always affect the "current" VFO

`VFOOperationModel.none` exists for radios with no VFO operations but no
catalog entry uses it today.

## Command Set Variations

| Command set | Filter byte | Echo | Radios |
|-------------|-------------|------|--------|
| `StandardIcomCommandSet` | Yes | No | Most radios (IC-7300/MK2, IC-7610, IC-7700, IC-7760, IC-7800, IC-785x, IC-905, IC-9100, receivers, D-STAR radios, Xiegu, …) |
| `StandardIcomCommandSet` | Yes | **Yes** | IC-7600, IC-7400 |
| `StandardIcomCommandSet` | No | No | IC-7000 |
| `IC7100CommandSet` | No | **Yes** | IC-7100, IC-705 |
| `IC9700CommandSet` | No | **Yes** | IC-9700 |
| `IC706CommandSet` | No | No | IC-706, IC-706MKII, IC-706MKIIG |
| `IC746CommandSet` | No | No | IC-746, IC-746PRO |
| `IC756CommandSet` | Yes | No | IC-756, IC-756PRO, IC-756PROII, IC-756PROIII |
| `ICF8101CommandSet` | No | No | IC-F8101 |

- **Filter byte:** mode set is `[0x06, mode, filter]` when required,
  `[0x06, mode]` otherwise. Radios that don't take it NAK the 3-byte form.
- **Echo:** the receive loop skips the echoed frame before reading the reply.
  The IC-7600 echo over USB is noted in Hamlib issue #583.
- **DATA modes** are a flag on the voice mode, not a filter byte; see
  `CLAUDE.md` ("Data modes are a flag on the voice mode") and
  `IcomCIVProtocol+Mode.swift`.

## Frequency Capabilities by Radio Type

Read the exact ranges from `capabilities.detailedFrequencyRanges`; the groups
below are for choosing test frequencies.

### HF / 6m transceivers
IC-7851, IC-7850, IC-7800, IC-7760, IC-7700, IC-7610, IC-7600, IC-7410,
IC-7300, IC-7300MK2, IC-7200, IC-756 family, IC-718, IC-703, IC-F8101 (HF SSB)

**Test frequencies:** 1.900 MHz (LSB), 7.100 MHz (LSB), 14.200 MHz (USB)

### HF + 2m
IC-746, IC-746PRO, IC-7400, IC-706, IC-706MKII

**Test frequencies:** HF as above, 145.000 MHz (FM)

### HF + 2m + 70cm
IC-7100, IC-705, IC-9100, IC-7000, IC-706MKIIG

**Test frequencies:** 14.200 MHz (USB), 145.000 MHz (FM), 435.000 MHz (FM)

### VHF/UHF (and up)
- IC-2730, ID-5100, ID-4100, ID-51, ID-52, ID-52 PLUS, ID-31 (70cm only), IC-92D
- IC-9700 (2m/70cm/23cm; **no HF or 6m transmit**), IC-910H, IC-970, IC-820H
- IC-905 (2m through 10 GHz)
- ID-1 (23cm only)

**Test frequencies:** 145.000 MHz, 435.000 MHz, 1.270 GHz where supported

### Receivers (no PTT, power or split)
IC-R75, IC-R8600, IC-R9500, IC-R30, IC-R20, IC-R6, IC-RX7, IC-R7100

## Radio-Specific Commands

Commands that only one radio implements are methods on `IcomCIVProtocol`
named with the model suffix (for example `setAttenuatorIC7100(_:)`), in
`Sources/RigControl/Protocols/Icom/RadioExtensions/`. Only the IC-7100,
IC-7600 and IC-9700 have such extensions; each method guards on
`radioModel` and throws `RigError.unsupportedOperation` on another radio.
Apps reach them through `RigController.vendorExtensions`. New radios should
compose a command set rather than add an extension (see `CLAUDE.md`).

## Power Control

- Icom radios take RF power as a percentage (`capabilities.powerUnits ==
  .percentage`), not watts, regardless of maximum output.
- Power command: `[0x14, 0x0A, BCD level]`.

**Source:** Hamlib GitHub issue #533.

## Test Strategy Requirements

### 1. Frequency Test
- Choose test frequencies inside the radio's ranges (IC-9700: 2m/70cm/23cm only)

### 2. Mode Test
- HF low bands (160m-40m): LSB; HF high bands (20m-10m): USB
- VHF/UHF: USB or FM; D-STAR radios can also test DV

### 3. VFO Test
- `.targetable`: use `.a` and `.b` directly
- `.mainSub`: use `.main` and `.sub`
- `.mainSubDualVFO`: exercise all four Main/Sub × A/B states
- `.currentOnly`: switch VFO, then operate

### 4. Split, Power and PTT Tests
- Skip for receivers
- Power: set 50 %, verify on the radio display
- PTT: key into a dummy load, check the TX indicator, unkey

The per-radio hardware validators that implement this live in
`Tools/SwiftRigControlTools/HardwareValidation/` (IC-7100, IC-7600, IC-9700,
ID-51) and `Tools/SwiftRigControlTools/InteractiveValidators/`.
