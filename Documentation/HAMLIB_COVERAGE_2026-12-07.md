# Hamlib operation coverage — 2026-12-07

**Measured Hamlib revision:** `rigctl` reports `SHA=49e08d4` (upstream `bdd8272`).
Library: branch `parity/m4-parameters-control`. Raw rows:
[HAMLIB_OPERATIONS_HEAD_2026-12-07.json](HAMLIB_OPERATIONS_HEAD_2026-12-07.json).

130 radios probed (the 8 SmartSDR slices are measured over TCP instead),
10911 declared operations:

| Verdict | Count | Meaning |
| --- | ---: | --- |
| yes | 5164 | accepted, and something was written to the fake radio |
| attempt | 4446 | written, then failed waiting for a reply the fake radio cannot give |
| local | 74 | answered without writing |
| no | 911 | refused |
| bridge | 316 | no rigctld command for it |

Against [the 2026-12-06 rows](HAMLIB_OPERATIONS_HEAD_2026-12-06.json): no operation
that was accepted or attempted then is refused now. `P`/`p` are now probed, so
parameter operations moved out of `bridge`; the (tr)uSDX is new.

This measures whether a path exists, not whether the bytes are right (the
differential documents do that) and not hardware behaviour.

| Radio | Protocol | core | mode | level | meter | func | vfo_op | scan | core_get | level_get | func_get | param_set | param_get | Accepted/attempted (excl. scope) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| DL2MAN truSDX | TRUSDXProtocol | 3/4 | 5/5 | – | – | – | – | – | 4/4 | – | – | – | – | 92% |
| Elecraft K2 | ElecraftProtocol | 10/11 | 6/6 | 6/6 | 1/1 | 2/2 | 3/3 | – | 10/11 | 6/6 | 2/2 | – | – | 95% |
| Elecraft K3 | ElecraftProtocol | 12/13 | 10/10 | 12/12 | 6/6 | 8/9 | 3/3 | – | 11/11 | 12/12 | 8/9 | – | – | 96% |
| Elecraft K3S | ElecraftProtocol | 12/13 | 10/10 | 12/12 | 6/6 | 8/9 | 3/3 | – | 11/11 | 12/12 | 8/9 | – | – | 96% |
| Elecraft K4 | ElecraftProtocol | 12/13 | 10/10 | 11/12 | 6/6 | 9/10 | 3/3 | – | 11/11 | 12/12 | 9/10 | – | – | 95% |
| Elecraft KX2 | ElecraftProtocol | 11/12 | 10/10 | 12/12 | 5/5 | 7/7 | 3/3 | – | 10/11 | 12/12 | 7/7 | – | – | 97% |
| Elecraft KX3 | ElecraftProtocol | 11/13 | 10/10 | 12/12 | 5/5 | 7/7 | 3/3 | – | 10/11 | 12/12 | 7/7 | – | – | 96% |
| FlexRadio 6000-series | KenwoodProtocol | 9/9 | 7/7 | 2/4 | – | – | – | – | 9/9 | 4/4 | – | – | – | 93% |
| FlexRadio PiHPSDR | KenwoodProtocol | 14/16 | 6/6 | 11/16 | 2/2 | 7/7 | 4/4 | 1/1 | 13/15 | 14/16 | 7/7 | – | – | 87% |
| FlexRadio PowerSDR | KenwoodProtocol | 8/8 | 7/8 | 11/11 | 4/4 | 6/8 | 4/4 | – | 8/8 | 11/11 | 6/8 | 0/1 | 0/1 | 90% |
| FlexRadio SDR-Console | KenwoodProtocol | 3/6 | 8/8 | 18/20 | 5/5 | 4/15 | 0/6 | 0/1 | 5/8 | 18/20 | 4/15 | – | – | 62% |
| FlexRadio Thetis | KenwoodProtocol | 8/8 | 7/8 | 11/11 | 4/4 | 6/8 | 4/4 | – | 8/8 | 11/11 | 6/8 | 0/1 | 0/1 | 90% |
| Hamgeek uSDX | HamgeekUSDXProtocol | 2/3 | 8/8 | – | – | – | – | – | 4/4 | – | – | – | – | 93% |
| Icom IC ID-1 | IcomCIVProtocol | 7/9 | 1/1 | 5/5 | 1/1 | 5/6 | 3/3 | 2/2 | 4/5 | 5/5 | 5/6 | 0/2 | 0/2 | 80% |
| Icom IC-2730 | IcomCIVProtocol | 10/13 | 2/2 | 5/5 | – | 3/3 | – | – | 9/12 | 5/5 | 3/3 | – | – | 86% |
| Icom IC-7000 | IcomCIVProtocol | 13/15 | 9/9 | 22/22 | 7/7 | 13/14 | 6/6 | 4/4 | 9/10 | 22/22 | 13/14 | 1/5 | 1/5 | 90% |
| Icom IC-703 | IcomCIVProtocol | 10/12 | 8/8 | 13/14 | 3/3 | 10/10 | 5/5 | 2/2 | 6/7 | 13/14 | 10/10 | – | – | 94% |
| Icom IC-705 | IcomCIVProtocol | 16/19 | 14/14 | 21/21 | 9/9 | 15/17 | 6/6 | 4/4 | 14/15 | 21/21 | 15/17 | 6/7 | 6/7 | 93% |
| Icom IC-706 | IcomCIVProtocol | 7/9 | 7/7 | – | – | – | 5/5 | – | 4/5 | – | – | – | – | 88% |
| Icom IC-706MKII | IcomCIVProtocol | 7/9 | 7/7 | – | – | – | 5/5 | – | 4/5 | – | – | – | – | 88% |
| Icom IC-706MKIIG | IcomCIVProtocol | 9/11 | 7/7 | 3/3 | 1/1 | 5/7 | 5/5 | 1/1 | 6/7 | 3/3 | 5/7 | – | – | 86% |
| Icom IC-7100 | IcomCIVProtocol | 15/18 | 13/13 | 23/23 | 9/9 | 14/14 | 6/6 | 4/4 | 13/15 | 23/23 | 13/13 | 4/5 | 4/5 | 95% |
| Icom IC-718 | IcomCIVProtocol | 7/9 | 7/7 | 10/10 | 1/1 | 9/9 | 5/5 | 1/1 | 5/7 | 10/10 | 9/9 | – | – | 94% |
| Icom IC-7200 | IcomCIVProtocol | 8/12 | 9/9 | 20/20 | 6/6 | 13/14 | 6/6 | 4/4 | 5/8 | 20/20 | 13/14 | 0/5 | 0/5 | 84% |
| Icom IC-7300 | IcomCIVProtocol | 14/17 | 12/12 | 22/22 | 9/9 | 15/17 | 6/6 | 4/4 | 12/13 | 22/22 | 15/17 | 5/7 | 6/7 | 92% |
| Icom IC-7300MK2 | IcomCIVProtocol | 14/17 | 12/12 | 22/22 | 9/9 | 15/17 | 6/6 | 4/4 | 12/13 | 22/22 | 15/17 | 5/7 | 6/7 | 92% |
| Icom IC-735 | IcomCIVProtocol | 2/4 | 5/5 | – | – | – | 2/2 | – | 2/3 | – | – | – | – | 78% |
| Icom IC-7400 | IcomCIVProtocol | 13/15 | 8/8 | 18/18 | 5/5 | 16/17 | 6/6 | 5/5 | 9/10 | 18/18 | 16/17 | 0/3 | 0/2 | 91% |
| Icom IC-7410 | IcomCIVProtocol | 14/16 | 11/11 | 20/20 | 6/6 | 14/14 | 6/6 | 5/5 | 12/13 | 20/20 | 14/14 | 0/2 | 0/2 | 94% |
| Icom IC-746 | IcomCIVProtocol | 11/13 | 8/8 | 18/18 | 5/5 | 14/15 | 5/5 | 5/5 | 10/11 | 18/18 | 14/15 | 0/1 | – | 94% |
| Icom IC-746PRO | IcomCIVProtocol | 13/15 | 8/8 | 18/18 | 5/5 | 16/17 | 6/6 | 5/5 | 9/10 | 18/18 | 16/17 | 0/3 | 0/2 | 91% |
| Icom IC-751 | IcomCIVProtocol | 3/5 | 6/6 | – | 2/2 | – | 2/2 | – | 2/3 | – | – | – | – | 83% |
| Icom IC-756 | IcomCIVProtocol | 8/10 | 8/8 | – | – | 1/1 | 5/5 | 5/5 | 6/7 | – | – | – | – | 91% |
| Icom IC-756PRO | IcomCIVProtocol | 13/15 | 8/8 | 17/17 | 2/2 | 13/13 | 5/5 | 5/5 | 10/11 | 17/17 | 12/12 | – | – | 97% |
| Icom IC-756PROII | IcomCIVProtocol | 13/15 | 8/8 | 19/19 | 2/2 | 13/13 | 5/5 | 5/5 | 10/11 | 19/19 | 12/12 | – | – | 97% |
| Icom IC-756PROIII | IcomCIVProtocol | 11/13 | 8/8 | 22/22 | 7/7 | 14/14 | 6/6 | 5/5 | 8/9 | 22/22 | 13/13 | 3/4 | 3/4 | 96% |
| Icom IC-7600 | IcomCIVProtocol | 15/17 | 12/14 | 23/23 | 9/9 | 17/17 | 6/6 | 5/5 | 14/15 | 23/23 | 17/17 | 3/5 | 3/5 | 94% |
| Icom IC-7610 | IcomCIVProtocol | 15/18 | 12/14 | 23/23 | 9/9 | 17/18 | 6/6 | 5/5 | 14/15 | 23/23 | 17/18 | 3/4 | 3/4 | 93% |
| Icom IC-7700 | IcomCIVProtocol | 15/17 | 12/14 | 24/24 | 9/9 | 17/17 | 6/6 | 5/5 | 12/14 | 24/24 | 17/17 | 0/2 | 0/2 | 93% |
| Icom IC-7760 | IcomCIVProtocol | 15/18 | 12/14 | 23/23 | 9/9 | 17/18 | 6/6 | 5/5 | 13/15 | 23/23 | 17/18 | 1/2 | 1/2 | 92% |
| Icom IC-7800 | IcomCIVProtocol | 15/17 | 12/14 | 24/24 | 9/9 | 18/18 | 6/6 | 5/5 | 13/15 | 24/24 | 18/18 | 0/2 | 0/2 | 93% |
| Icom IC-7850 | IcomCIVProtocol | 15/17 | 12/14 | 24/24 | 9/9 | 18/18 | 6/6 | 5/5 | 14/15 | 24/24 | 18/18 | 3/5 | 4/5 | 95% |
| Icom IC-7851 | IcomCIVProtocol | 15/17 | 12/14 | 24/24 | 9/9 | 18/18 | 6/6 | 5/5 | 14/15 | 24/24 | 18/18 | 3/5 | 4/5 | 95% |
| Icom IC-820H | IcomCIVProtocol | 2/4 | 4/4 | – | – | – | 4/4 | 1/1 | 2/3 | – | – | – | – | 81% |
| Icom IC-905 | IcomCIVProtocol | 16/19 | 14/14 | 21/21 | 9/9 | 15/17 | 5/5 | 4/4 | 14/15 | 21/21 | 15/17 | 6/8 | 7/8 | 93% |
| Icom IC-9100 | IcomCIVProtocol | 14/16 | 10/10 | 21/21 | 2/2 | 15/15 | 6/6 | 4/4 | 13/14 | 21/21 | 14/14 | 0/2 | 0/2 | 94% |
| Icom IC-910H | IcomCIVProtocol | 12/14 | 4/4 | 15/15 | 1/1 | 11/11 | 5/5 | 1/1 | 9/10 | 15/15 | 10/10 | – | – | 96% |
| Icom IC-92D | IcomCIVProtocol | – | 3/3 | 5/5 | 1/1 | 5/6 | 3/3 | 2/2 | – | 5/5 | 5/6 | 0/2 | 0/2 | 82% |
| Icom IC-970 | IcomCIVProtocol | 2/4 | 4/4 | – | – | – | 2/2 | – | 2/3 | – | – | – | – | 76% |
| Icom IC-9700 | IcomCIVProtocol | 15/18 | 9/9 | 22/22 | 9/9 | 16/18 | 5/5 | 3/3 | 13/14 | 22/22 | 16/18 | 7/9 | 8/9 | 92% |
| Icom IC-F8101 | IcomCIVProtocol | 7/9 | 5/11 | 9/9 | 1/1 | 8/9 | – | 1/1 | 6/7 | 9/9 | 7/8 | – | – | 82% |
| Icom IC-R20 | IcomCIVProtocol | 2/2 | 6/6 | – | 1/1 | – | – | – | 2/2 | – | – | – | – | 100% |
| Icom IC-R30 | IcomCIVProtocol | 10/12 | 12/20 | 4/4 | 2/2 | 6/8 | 3/3 | – | 9/10 | 4/4 | 6/8 | – | – | 78% |
| Icom IC-R6 | IcomCIVProtocol | 5/5 | 3/3 | 3/3 | 2/2 | 4/5 | – | – | 5/5 | 3/3 | 4/5 | – | – | 93% |
| Icom IC-R7100 | IcomCIVProtocol | 4/6 | 5/5 | 3/3 | 1/1 | 1/1 | 2/2 | 1/1 | 3/4 | 3/3 | 1/1 | 0/1 | 0/1 | 82% |
| Icom IC-R75 | IcomCIVProtocol | 6/8 | 8/9 | 10/10 | 2/2 | 3/3 | 3/3 | 2/2 | 3/4 | 10/10 | 3/3 | 0/5 | 0/5 | 78% |
| Icom IC-R8600 | IcomCIVProtocol | 10/12 | 10/18 | 10/11 | 2/2 | 12/12 | 3/3 | 5/5 | 8/10 | 11/11 | 12/12 | 4/4 | 4/4 | 87% |
| Icom IC-R9500 | IcomCIVProtocol | 9/11 | 9/10 | 13/13 | 1/1 | 7/7 | 3/3 | 4/4 | 7/9 | 13/13 | 7/7 | 0/2 | 0/2 | 89% |
| Icom IC-RX7 | IcomCIVProtocol | 2/2 | 3/3 | – | 1/1 | – | – | – | 2/2 | – | – | – | – | 100% |
| Icom ID-31 | IcomCIVProtocol | 10/10 | 3/3 | 5/5 | 1/1 | 5/5 | – | – | 9/9 | 5/5 | 5/5 | – | – | 100% |
| Icom ID-4100 | IcomCIVProtocol | 10/10 | 3/3 | 5/5 | 1/1 | 5/5 | – | – | 10/10 | 5/5 | 5/5 | – | – | 100% |
| Icom ID-51 | IcomCIVProtocol | 11/11 | 3/3 | 5/5 | 1/1 | 5/5 | – | – | 9/9 | 5/5 | 5/5 | – | – | 100% |
| Icom ID-5100 | IcomCIVProtocol | 14/14 | 5/5 | 5/5 | 1/1 | 6/6 | – | – | 11/11 | 5/5 | 6/6 | – | – | 100% |
| Icom ID-52 | IcomCIVProtocol | 11/11 | 4/4 | 6/6 | 1/1 | 5/5 | – | – | 9/9 | 6/6 | 5/5 | – | – | 100% |
| Icom ID-52 PLUS | IcomCIVProtocol | 11/11 | 4/4 | 6/6 | 1/1 | 5/5 | – | – | 9/9 | 6/6 | 5/5 | – | – | 100% |
| Kenwood TH-D72 | THD72Protocol | 12/14 | 3/3 | 4/5 | – | 4/4 | – | – | 12/14 | 5/5 | 4/4 | 1/2 | 1/2 | 86% |
| Kenwood TH-D72A | THD72Protocol | 12/14 | 3/3 | 4/5 | – | 4/4 | – | – | 12/14 | 5/5 | 4/4 | 1/2 | 1/2 | 86% |
| Kenwood TH-D74 | THD72Protocol | 9/14 | 9/9 | 5/5 | – | 2/2 | – | – | 9/14 | 5/5 | 2/2 | 0/1 | 1/1 | 79% |
| Kenwood TH-D75 | THD72Protocol | 10/12 | 9/9 | 5/5 | 1/1 | 3/3 | – | – | 9/11 | 5/5 | 3/3 | – | – | 91% |
| Kenwood TH-F6A | THFamilyCAT | 5/7 | 6/6 | 5/6 | – | 3/4 | 2/2 | – | 4/6 | 6/6 | 3/3 | 3/3 | 3/3 | 86% |
| Kenwood TH-F7E | THFamilyCAT | 5/7 | 6/6 | 5/6 | – | 3/4 | 2/2 | – | 4/6 | 6/6 | 3/3 | 3/3 | 3/3 | 86% |
| Kenwood TM-D710(G) | TMFamilyCAT | 10/15 | 3/3 | 2/2 | – | 7/8 | 2/2 | – | 9/14 | 2/2 | 7/7 | 3/3 | 3/3 | 81% |
| Kenwood TM-V71(A) | TMFamilyCAT | 10/12 | 3/3 | 2/2 | – | 7/8 | 2/2 | – | 9/11 | 2/2 | 7/7 | 3/3 | 3/3 | 90% |
| Kenwood TS-2000 | KenwoodProtocol | 14/17 | 8/8 | 20/20 | 5/5 | 15/15 | 6/6 | 1/1 | 13/15 | 20/20 | 15/15 | – | – | 95% |
| Kenwood TS-450S | KenwoodProtocol | 10/12 | 8/8 | 0/2 | 2/4 | 3/3 | 2/2 | 1/1 | 10/12 | 0/2 | 3/3 | – | – | 79% |
| Kenwood TS-480HX | KenwoodProtocol | 12/13 | 8/8 | 20/20 | 5/5 | 12/12 | 6/6 | – | 11/11 | 19/19 | 12/12 | – | – | 99% |
| Kenwood TS-480SAT | KenwoodProtocol | 12/13 | 8/8 | 20/20 | 5/5 | 12/12 | 6/6 | – | 11/11 | 19/19 | 12/12 | – | – | 99% |
| Kenwood TS-570D | KenwoodProtocol | 13/15 | 6/6 | 9/11 | 1/1 | 10/10 | 2/2 | 1/1 | 12/14 | 9/11 | 10/10 | – | – | 90% |
| Kenwood TS-570S | KenwoodProtocol | 13/15 | 6/6 | 9/11 | 1/1 | 10/10 | 2/2 | 1/1 | 12/14 | 9/11 | 10/10 | – | – | 90% |
| Kenwood TS-590S | KenwoodProtocol | 13/16 | 12/12 | 19/20 | 6/6 | 12/12 | 4/4 | 1/1 | 12/14 | 19/19 | 12/12 | – | – | 94% |
| Kenwood TS-590SG | KenwoodProtocol | 13/16 | 12/12 | 19/20 | 6/6 | 12/12 | 4/4 | 1/1 | 12/14 | 19/19 | 12/12 | – | – | 94% |
| Kenwood TS-690S | KenwoodProtocol | 10/12 | 8/8 | 0/1 | 1/3 | 3/3 | 2/2 | 1/1 | 10/12 | 0/1 | 3/3 | 0/1 | 0/1 | 79% |
| Kenwood TS-850S | KenwoodProtocol | 9/11 | 8/8 | 0/3 | 5/5 | 2/2 | 2/2 | – | 10/12 | 0/3 | 2/2 | – | – | 79% |
| Kenwood TS-870S | KenwoodProtocol | 13/14 | 8/8 | 8/8 | 4/4 | 7/7 | – | – | 12/13 | 8/8 | 7/7 | – | – | 97% |
| Kenwood TS-890S | KenwoodProtocol | 14/15 | 11/14 | 8/8 | 8/9 | 12/13 | 6/6 | – | 13/13 | 8/8 | 12/13 | – | – | 92% |
| Kenwood TS-940S | KenwoodProtocol | 8/10 | 6/6 | – | – | 1/1 | 2/2 | 1/1 | 9/11 | – | – | – | – | 87% |
| Kenwood TS-950S | KenwoodProtocol | 7/8 | 6/6 | – | 1/1 | – | – | – | 7/8 | – | – | – | – | 91% |
| Kenwood TS-950SDX | KenwoodProtocol | 7/8 | 6/6 | – | 1/1 | – | – | – | 7/8 | – | – | – | – | 91% |
| Kenwood TS-990S | KenwoodProtocol | 14/16 | 10/17 | 12/16 | 3/3 | 7/7 | 3/3 | 1/1 | 12/13 | 13/16 | 7/7 | – | – | 82% |
| Lab599 TX-500 | KenwoodProtocol | 13/15 | 6/6 | 12/16 | 2/2 | 9/9 | 4/4 | 1/1 | 12/14 | 13/16 | 9/9 | – | – | 88% |
| QRP Labs QMX | QRPLabsQMXProtocol | 5/6 | 2/4 | – | 3/3 | – | – | – | 6/7 | – | – | – | – | 80% |
| Ten-Tec Eagle | TenTecOrionProtocol | 6/8 | 6/6 | 5/5 | 2/3 | 1/1 | 2/2 | – | 7/9 | 5/5 | 1/1 | – | – | 87% |
| Ten-Tec Jupiter (TT-538) | TenTecLegacyProtocol | 2/6 | 0/5 | 5/6 | 2/2 | 3/3 | – | – | 1/6 | 6/6 | 3/3 | – | – | 59% |
| Ten-Tec Orion (TT-565) | TenTecOrionProtocol | 9/13 | 7/7 | 16/16 | 2/2 | 4/4 | 5/5 | – | 9/13 | 16/16 | 4/4 | – | – | 90% |
| Ten-Tec Orion II (TT-566) | TenTecOrionProtocol | 9/13 | 7/7 | 16/16 | 2/2 | 4/4 | 5/5 | – | 9/13 | 16/16 | 4/4 | – | – | 90% |
| Ten-Tec Pegasus (TT-550) | TenTecLegacyProtocol | 2/8 | 5/6 | 13/14 | 2/3 | 3/4 | 0/1 | – | 3/9 | 13/14 | 3/4 | – | – | 69% |
| Ten-Tec RX-320 | TenTecLegacyProtocol | 1/1 | 4/4 | 2/4 | 1/1 | – | – | – | 2/2 | 2/4 | – | – | – | 75% |
| Xiegu G90 | IcomCIVProtocol | 14/16 | 11/11 | 9/9 | 2/2 | 12/12 | 6/6 | 4/4 | 10/11 | 9/9 | 12/12 | 0/4 | 0/4 | 89% |
| Xiegu X6100 | IcomCIVProtocol | 13/15 | 12/12 | 17/18 | 3/3 | 13/14 | 6/6 | 4/4 | 9/10 | 17/18 | 13/14 | 0/4 | 0/4 | 87% |
| Xiegu X6200 | IcomCIVProtocol | 13/15 | 12/12 | 17/18 | 3/3 | 13/14 | 6/6 | 4/4 | 9/10 | 17/18 | 13/14 | 0/4 | 0/4 | 87% |
| Yaesu FT-100 | YaesuFT100CAT | 7/9 | 8/8 | 0/1 | 6/6 | 0/2 | – | – | 9/10 | – | – | – | – | 83% |
| Yaesu FT-1000MP | YaesuFT1000MPCAT | 8/8 | 6/6 | 0/1 | 7/7 | 2/11 | 0/5 | – | 8/8 | – | 2/11 | – | – | 57% |
| Yaesu FT-1000MP MARK-V | YaesuFT1000MPCAT | 8/8 | 6/6 | 0/1 | 7/7 | 2/11 | 0/5 | – | 8/8 | – | 2/11 | – | – | 57% |
| Yaesu FT-1000MP MARK-V Field | YaesuFT1000MPCAT | 8/8 | 6/6 | 0/1 | 7/7 | 2/11 | 0/5 | – | 8/8 | – | 2/11 | – | – | 57% |
| Yaesu FT-2000 | YaesuCATProtocol | 16/18 | 13/13 | 21/21 | 9/9 | 16/16 | 10/10 | 1/1 | 16/18 | 20/21 | 16/16 | 0/1 | 0/1 | 95% |
| Yaesu FT-450 | YaesuCATProtocol | 13/16 | 10/10 | 18/18 | 5/5 | 12/12 | 8/8 | 1/1 | 13/16 | 17/18 | 12/12 | 0/1 | 0/1 | 92% |
| Yaesu FT-450D | YaesuCATProtocol | 13/16 | 10/10 | 18/18 | 5/5 | 12/12 | 8/8 | 1/1 | 13/16 | 17/18 | 12/12 | 0/1 | 0/1 | 92% |
| Yaesu FT-710 | YaesuCATProtocol | 15/18 | 14/14 | 22/22 | 9/9 | 15/15 | 10/10 | 1/1 | 15/17 | 21/22 | 15/15 | 0/1 | 0/1 | 94% |
| Yaesu FT-817 | YaesuPortableCAT | 10/15 | 9/13 | 0/1 | 6/6 | 4/5 | 1/1 | – | 5/8 | – | – | – | – | 71% |
| Yaesu FT-818 | YaesuPortableCAT | 11/15 | 9/13 | 0/1 | 5/5 | 3/4 | 1/1 | – | 7/8 | – | – | – | – | 76% |
| Yaesu FT-847 | YaesuFT847CAT | 11/11 | 6/6 | 0/1 | 3/3 | 2/2 | – | – | 6/6 | – | – | – | – | 96% |
| Yaesu FT-847UNI | YaesuFT847CAT | 9/11 | 6/6 | 0/1 | 0/3 | 2/2 | – | – | 1/6 | – | – | – | – | 62% |
| Yaesu FT-857 | YaesuPortableCAT | 11/15 | 9/11 | 0/3 | 3/3 | 4/5 | 1/1 | – | 6/7 | 0/2 | – | – | – | 72% |
| Yaesu FT-857D | YaesuPortableCAT | 11/15 | 9/11 | 0/3 | 3/3 | 4/5 | 1/1 | – | 6/7 | 0/2 | – | – | – | 72% |
| Yaesu FT-891 | YaesuCATProtocol | 12/16 | 11/11 | 22/22 | 8/8 | 13/13 | 9/9 | 1/1 | 12/15 | 21/22 | 13/13 | 0/1 | 0/1 | 92% |
| Yaesu FT-897 | YaesuPortableCAT | 10/14 | 7/9 | 0/1 | 5/5 | 4/5 | 1/1 | – | 5/6 | – | – | – | – | 78% |
| Yaesu FT-897D | YaesuPortableCAT | 11/15 | 7/9 | 0/1 | 5/5 | 3/3 | 1/1 | – | 6/7 | – | – | – | – | 80% |
| Yaesu FT-920 | YaesuFT1000MPCAT | 8/8 | 8/9 | 0/1 | – | 0/1 | – | – | 9/9 | 0/1 | 0/2 | – | – | 80% |
| Yaesu FT-950 | YaesuCATProtocol | 16/18 | 11/11 | 20/20 | 3/3 | 15/15 | 10/10 | 1/1 | 16/18 | 19/20 | 15/15 | 0/1 | 0/1 | 94% |
| Yaesu FT-991 | YaesuCATProtocol | 16/20 | 14/14 | 23/23 | 9/9 | 16/16 | 9/9 | 1/1 | 16/19 | 22/23 | 16/16 | 0/1 | 0/1 | 93% |
| Yaesu FT-991A | YaesuCATProtocol | 16/20 | 14/14 | 23/23 | 9/9 | 16/16 | 9/9 | 1/1 | 16/19 | 22/23 | 16/16 | 0/1 | 0/1 | 93% |
| Yaesu FTDX-10 | YaesuCATProtocol | 15/18 | 14/14 | 22/22 | 9/9 | 15/15 | 10/10 | 1/1 | 15/17 | 21/22 | 15/15 | 0/1 | 0/1 | 94% |
| Yaesu FTDX-101D | YaesuCATProtocol | 16/19 | 14/14 | 22/22 | 10/10 | 15/16 | 10/10 | 1/1 | 16/18 | 21/22 | 15/16 | 0/1 | 0/1 | 93% |
| Yaesu FTDX-101MP | YaesuCATProtocol | 16/19 | 14/14 | 22/22 | 10/10 | 15/16 | 10/10 | 1/1 | 16/18 | 21/22 | 15/16 | 0/1 | 0/1 | 93% |
| Yaesu FTDX-1200 | YaesuCATProtocol | 16/18 | 12/12 | 21/21 | 9/9 | 13/13 | 10/10 | 1/1 | 16/18 | 20/21 | 13/13 | 0/1 | 0/1 | 94% |
| Yaesu FTDX-3000 | YaesuCATProtocol | 16/18 | 13/13 | 21/21 | 9/9 | 16/16 | 10/10 | 1/1 | 16/18 | 20/21 | 16/16 | 0/1 | 0/1 | 95% |
| Yaesu FTDX-5000 | YaesuCATProtocol | 16/18 | 13/13 | 21/21 | 9/9 | 16/16 | 10/10 | 1/1 | 16/18 | 20/21 | 16/16 | 0/1 | 0/1 | 95% |
| Yaesu FTDX-9000 | YaesuCATProtocol | 15/17 | 10/10 | 19/21 | 3/3 | 12/12 | 10/10 | 1/1 | 15/17 | 18/21 | 12/12 | – | – | 92% |
| Yaesu FTX-1 | YaesuCATProtocol | 18/21 | 15/16 | 24/24 | 9/9 | 16/18 | 7/10 | – | 17/19 | 24/24 | 16/18 | – | – | 91% |
| Yaesu mcHF QRP | YaesuFT847CAT | 11/11 | 6/6 | 0/1 | 3/3 | 2/2 | – | – | 6/6 | – | – | – | – | 96% |
