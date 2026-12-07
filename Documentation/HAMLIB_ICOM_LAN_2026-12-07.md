# Icom LAN: SwiftRigControl vs Hamlib (2026-12-07)

Milestone 7e. `Scripts/hamlib-icom-lan-diff.py` runs Hamlib's `rigctl -m 3096`
(IC-9700 Network, `rigs/icom/network_*.c`) and `HamlibDiffClient --icom-lan`
against one simulator, `FakeIcomRadio`, which the `IcomLANFakeServer` test
serves as a stand-alone process. The simulator records every datagram it
receives on its control, CI-V and audio sockets; the script compares what each
implementation sent.

**Measured Hamlib revision:** `rigctl` reports `SHA=49e08d4`. It was built from
the `~/Developer/hamlib` working tree at upstream master `bdd8272` (a merge
commit; the version stamp names the last non-merge commit, so the script's
"source is ahead of the build" warning is a false alarm here). The previous
reference build (`91e7b97`) has no network models; this one lists 3095-3100.

## What is compared

- The sequence of packet kinds on the control and CI-V sockets. Idles, pings and
  retransmit requests depend on timing, so they are counted, not compared.
- Every other packet byte for byte after the 16-byte header, with the sequence
  and the two connection ids masked (they are per connection), and only these
  fields masked on top: the login's client name (`hamlib` vs `SwiftRigControl`,
  offsets `0x60-0x6f`) and the connection-info request's local CI-V and audio
  ports (`0x7c-0x83`, ephemeral).
- For CI-V frame packets, only that they exist on the CI-V socket: the frames
  belong to the CI-V layer, which the serial differentials cover, and each
  library asks the radio different questions when it connects (Hamlib sent 7,
  this library 6).

## Result

| Scenario | Control socket | CI-V socket |
| --- | --- | --- |
| Connect, read, set, close (`f`, `F 145500000`, `f`) | MATCH: probe, ready, login, token, connection info, token remove, disconnect | MATCH: probe, ready, open, close, disconnect |
| Wrong password | MATCH: probe, ready, login, disconnect | no CI-V socket traffic on either side |
| Radio not advertised (simulator advertises IC-7610) | MATCH: login, token, token remove, disconnect (the failed connect hands the token back on both) | no CI-V socket traffic on either side |

Every handshake packet matched byte for byte apart from the masked fields,
including the token request ids, the authentication inner sequences, the
credential encoding, codecs, sample rates and the buffer settings in the
connection-info request.

## Fixed by this audit

- **The CI-V stream close carried the wrong send sequence.** Hamlib sends 0
  whatever was sent before (`icom_network_session_send_stream_close`,
  `network_session.c:2955`); this library sent the running CI-V counter (6 after
  a short session). `IcomLANSession.closeStreams` now sends 0, and
  `closeGivesTheTokenBackAndDisconnectsEverySocket` checks it.

## Intentional differences

- Client name on the wire (`SwiftRigControl`, configurable) rather than `hamlib`.
- Hamlib sends more idles and pings in these runs because its session lived
  longer: its open-time CI-V probes include commands this simulator does not
  answer, so it waits out timeouts. That is timing, not protocol.

## Limits

- The simulator was written from Hamlib's `network_*.c` and `icom_network_mock.c`
  by the same author as the implementation under test, so a MATCH shows the two
  clients behave alike toward a simulator built from Hamlib's reading of the
  protocol, **not** that either works on a radio. Hamlib's own status is Beta for
  the IC-705, IC-7610 and IC-9700 over the network and untested for the IC-905,
  IC-7760 and IC-7300MK2.
- Only the IC-9700 model (3096) was run; the six models differ only in the name
  the radio advertises, which `IcomLANModelTests` covers.
- Retransmit, loss, duplicate, restart, liveness and reconnect are covered by
  the Swift tests against the simulator, not by this differential: Hamlib's
  `rigctl` cannot be made to lose packets on demand here.
- No hardware was used. The IC-9700 on the author's bench is the one LAN-capable
  radio available; a live check is open and does not gate the milestone.

Raw results: `HAMLIB_ICOM_LAN_2026-12-07.json`.

## Reproduce

```
swift build --build-tests
(cd Tools/SwiftRigControlTools && swift build --product HamlibDiffClient)
Scripts/hamlib-icom-lan-diff.py --verbose
```
