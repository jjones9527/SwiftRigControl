# Radio catalog

Pick a radio definition from its vendor namespace.

## Overview

Radios live under vendor namespaces on ``RadioDefinition``: `.Icom`,
`.Yaesu`, `.Kenwood`, `.Elecraft`, `.Xiegu`, `.TenTec`, `.Lab599`,
`.Flex`, `.QRPLabs`, `.Hamgeek` and `.DL2MAN`. Icom entries are factory
functions, so they take an optional CI-V address
(`.Icom.ic7600(civAddress: 0x7B)`); every other vendor uses static
properties (`.Yaesu.ftdx10`, `.Kenwood.ts890S`).

Iterate `RadioDefinition.allSupportedRadios`, or a vendor's `allRadios`
(for example `RadioDefinition.Icom.allRadios`), rather than hard-coding a
list. Each definition carries a `verificationStatus`: six radios are
verified on real hardware (IC-7100, IC-7600, IC-9700, ID-51A Plus,
Elecraft K2, Kenwood TH-D72A) and the rest are definition-only. See
<doc:VerificationStatus>.

The lists below show the common models, not every entry.

### Icom

```swift
// Flagship and high-end HF
.Icom.ic7851()   .Icom.ic7800()   .Icom.ic7760()   .Icom.ic7700()
.Icom.ic7610()   .Icom.ic7600()   // IC-7600 hardware-verified

// HF transceivers
.Icom.ic7300()   .Icom.ic7300MK2()   .Icom.ic7410()   .Icom.ic7200()
.Icom.ic756PROIII()   .Icom.ic756PROII()   .Icom.ic756PRO()   .Icom.ic756()
.Icom.ic746PRO()   .Icom.ic746()

// HF + VHF/UHF
.Icom.ic9100()   .Icom.ic7100()   // IC-7100 hardware-verified
.Icom.ic705()    .Icom.ic7000()   .Icom.ic706MKIIG()   .Icom.ic706MKII()   .Icom.ic706()

// VHF/UHF
.Icom.ic9700()   // hardware-verified
.Icom.ic910H()   .Icom.ic2730()   .Icom.id5100()   .Icom.id4100()
.Icom.id51()     // hardware-verified on an ID-51A Plus

// Receivers
.Icom.icR9500()   .Icom.icR8600()   .Icom.icR75()
```

Also: `ic703()`, `ic718()`, `ic735()`, `ic7400()`, `ic751()`, `ic7850()`,
`ic820H()`, `ic905()`, `ic92D()`, `ic970()`, `icF8101()`, `icR20()`,
`icR30()`, `icR6()`, `icR7100()`, `icRX7()`, `id1()`, `id31()`, `id52()`,
`id52Plus()`.

### Elecraft

`.Elecraft.k2` (hardware-verified), `.k3`, `.k3S`, `.k4`, `.kx2`, `.kx3`.

### Yaesu

```swift
// Modern
.Yaesu.ftdx10   .Yaesu.ftdx101D   .Yaesu.ftdx101MP   .Yaesu.ft991A
.Yaesu.ft710    .Yaesu.ft891      .Yaesu.ft817       .Yaesu.ft857D
.Yaesu.ft897D   .Yaesu.ft450D

// Legacy
.Yaesu.ft1000MP   .Yaesu.ft857   .Yaesu.ft897   .Yaesu.ft450
```

Also: `ft100`, `ft1000MPMkV`, `ft1000MPMkVField`, `ft2000`, `ft818`,
`ft847`, `ft847UNI`, `ft920`, `ft950`, `ft991`, `ftdx1200`, `ftdx3000`,
`ftdx5000`, `ftdx9000`, `ftx1`, `mchfQRP`.

### Kenwood

```swift
// Modern
.Kenwood.ts890S   .Kenwood.ts990S   .Kenwood.ts590SG   .Kenwood.ts590S
.Kenwood.ts480SAT .Kenwood.ts480HX  .Kenwood.ts2000    .Kenwood.ts870S
.Kenwood.tmD710   .Kenwood.tmV71    .Kenwood.thd74
.Kenwood.thd72A   // hardware-verified

// Legacy HF
.Kenwood.ts850S   .Kenwood.ts570D   .Kenwood.ts570S
```

Also: `thd72`, `thd75`, `thF6A`, `thF7E`, `ts450S`, `ts690S`, `ts940S`,
`ts950S`, `ts950SDX`.

### Other vendors

| Namespace | Definitions |
|---|---|
| `Xiegu` | `g90`, `x6100`, `x6200` |
| `Flex` | `flex6000`, `smartSDRA` … `smartSDRH`, `powerSDR`, `thetis`, `sdrConsole`, `pihpsdr` |
| `TenTec` | `eagle`, `jupiter`, `orion`, `orionII`, `pegasus`, `rx320` |
| `Lab599` | `tx500` |
| `QRPLabs` | `qmx`, `qcxQDX` |
| `Hamgeek` | `usdx` |
| `DL2MAN` | `truSDX` |

Serial defaults (stop bits, parity, flow control) and the default baud rate
come with each definition; pass `baudRate: nil` to use them.

## See Also

- <doc:ControllingARadio>
- <doc:VerificationStatus>
- <doc:AddingRadios>
