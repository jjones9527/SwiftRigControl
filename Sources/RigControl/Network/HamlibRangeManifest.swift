// Transcribed by a one-off script from `rigctl -m <model> -u` (rigctl Hamlib
// 5.0.0~git 2026-12-24T01:58:48Z SHA=ba5c3640c), the "RX/TX ranges" and
// "Tuning steps" blocks. Hamlib 4.7.2 lacks the TH-D75 (model 2059) and has no
// D-STAR bit on the TH-D74 RX ranges and steps; this follows master.
// Do not edit by hand; re-transcribe when the backends change upstream.

/// Hamlib's frequency-range and tuning-step caps for radios whose
/// `\dump_state` must match them line for line, keyed by
/// `RadioDefinition.fullName`. Radios not listed print the bridge's
/// capability-derived ranges (``RigctldCommandHandler/dumpState()``).
///
/// Each entry is the list `rig_init` chooses (rig.c:1269-1283 at
/// ba5c3640c): `rx_range_list1` / `tx_range_list1`, or the `*_list2` pair when
/// list 1 is empty (TH-D72, TH-D74). Powers are mW, -1 on RX ranges; `vfo`
/// and `ant` are RIG_VFO_* / RIG_ANT_* masks (RIG_VFO_MEM is 0x10000000).
///
/// Divergence: when list 1 is empty, rig.c:1279-1281 copies
/// `rx_range_list2` into the state's *TX* list and `tx_range_list2` into its
/// *RX* list, so rigctld prints a TH-D72's 144-148 / 430-440 MHz TX bands as
/// RX ranges and its 118-174 / 320-524 MHz RX bands as TX ranges. We print
/// them the right way round, as the caps (`rigctl -u`, thd72.c:1711-1720)
/// declare them; a client checking TX limits then sees the real TX bands.
enum HamlibRangeManifest {
    /// One `freq_range_t`: the seven fields of a `dump_state` range line.
    struct Range: Sendable, Equatable {
        let start: UInt64
        let end: UInt64
        let modes: UInt64
        let lowPower: Int
        let highPower: Int
        let vfo: UInt32
        let ant: UInt32
    }

    /// One `tuning_step_list` entry: RIG_MODE mask and step in Hz.
    struct Step: Sendable, Equatable {
        let modes: UInt64
        let hz: Int
    }

    /// A radio's RX ranges, TX ranges and tuning steps, in caps order.
    struct Entry: Sendable, Equatable {
        let rx: [Range]
        let tx: [Range]
        let steps: [Step]
    }

    static let entries: [String: Entry] = [
        // Hamlib model 2033 (range_list2)
        "Kenwood TH-D72": Entry(
            rx: [
                Range(start: 118000000, end: 174000000, modes: 0x200021, lowPower: -1, highPower: -1, vfo: 0x3, ant: 0x0),
                Range(start: 320000000, end: 524000000, modes: 0x200021, lowPower: -1, highPower: -1, vfo: 0x3, ant: 0x0)],
            tx: [
                Range(start: 144000000, end: 148000000, modes: 0x200020, lowPower: 50, highPower: 5000, vfo: 0x3, ant: 0x0),
                Range(start: 430000000, end: 440000000, modes: 0x200020, lowPower: 50, highPower: 5000, vfo: 0x3, ant: 0x0)],
            steps: [Step(modes: 0x200021, hz: 5000), Step(modes: 0x200021, hz: 6250), Step(modes: 0x200021, hz: 8330), Step(modes: 0x200021, hz: 10000), Step(modes: 0x200021, hz: 12500), Step(modes: 0x200021, hz: 15000), Step(modes: 0x200021, hz: 20000), Step(modes: 0x200021, hz: 25000), Step(modes: 0x200021, hz: 30000), Step(modes: 0x200021, hz: 50000)]),
        // Hamlib model 2033 (range_list2)
        "Kenwood TH-D72A": Entry(
            rx: [
                Range(start: 118000000, end: 174000000, modes: 0x200021, lowPower: -1, highPower: -1, vfo: 0x3, ant: 0x0),
                Range(start: 320000000, end: 524000000, modes: 0x200021, lowPower: -1, highPower: -1, vfo: 0x3, ant: 0x0)],
            tx: [
                Range(start: 144000000, end: 148000000, modes: 0x200020, lowPower: 50, highPower: 5000, vfo: 0x3, ant: 0x0),
                Range(start: 430000000, end: 440000000, modes: 0x200020, lowPower: 50, highPower: 5000, vfo: 0x3, ant: 0x0)],
            steps: [Step(modes: 0x200021, hz: 5000), Step(modes: 0x200021, hz: 6250), Step(modes: 0x200021, hz: 8330), Step(modes: 0x200021, hz: 10000), Step(modes: 0x200021, hz: 12500), Step(modes: 0x200021, hz: 15000), Step(modes: 0x200021, hz: 20000), Step(modes: 0x200021, hz: 25000), Step(modes: 0x200021, hz: 30000), Step(modes: 0x200021, hz: 50000)]),
        // Hamlib model 2042 (range_list2)
        "Kenwood TH-D74": Entry(
            rx: [
                Range(start: 118000000, end: 174000000, modes: 0x12000ef, lowPower: -1, highPower: -1, vfo: 0x3, ant: 0x0),
                Range(start: 320000000, end: 524000000, modes: 0x12000ef, lowPower: -1, highPower: -1, vfo: 0x3, ant: 0x0)],
            tx: [
                Range(start: 144000000, end: 148000000, modes: 0x20, lowPower: 50, highPower: 5000, vfo: 0x3, ant: 0x0),
                Range(start: 430000000, end: 440000000, modes: 0x20, lowPower: 50, highPower: 5000, vfo: 0x3, ant: 0x0)],
            steps: [Step(modes: 0x12000ef, hz: 5000), Step(modes: 0x12000ef, hz: 6250), Step(modes: 0x12000ef, hz: 10000), Step(modes: 0x12000ef, hz: 12500), Step(modes: 0x12000ef, hz: 15000), Step(modes: 0x12000ef, hz: 20000), Step(modes: 0x12000ef, hz: 25000), Step(modes: 0x12000ef, hz: 30000), Step(modes: 0x12000ef, hz: 50000), Step(modes: 0x12000ef, hz: 100000)]),
        // Hamlib model 2059 (range_list1)
        "Kenwood TH-D75": Entry(
            rx: [
                Range(start: 136000000, end: 174000000, modes: 0x1200020, lowPower: -1, highPower: -1, vfo: 0x1, ant: 0x0),
                Range(start: 410000000, end: 470000000, modes: 0x1200020, lowPower: -1, highPower: -1, vfo: 0x1, ant: 0x0),
                Range(start: 100000, end: 76000000, modes: 0x12000ef, lowPower: -1, highPower: -1, vfo: 0x2, ant: 0x0),
                Range(start: 76000000, end: 108000000, modes: 0x40, lowPower: -1, highPower: -1, vfo: 0x2, ant: 0x0),
                Range(start: 108000000, end: 524000000, modes: 0x12000ef, lowPower: -1, highPower: -1, vfo: 0x2, ant: 0x0)],
            tx: [
                Range(start: 144000000, end: 146000000, modes: 0x1200020, lowPower: 50, highPower: 5000, vfo: 0x1, ant: 0x0),
                Range(start: 430000000, end: 440000000, modes: 0x1200020, lowPower: 50, highPower: 5000, vfo: 0x1, ant: 0x0)],
            steps: [Step(modes: 0x12000ef, hz: 20), Step(modes: 0x12000ef, hz: 100), Step(modes: 0x12000ef, hz: 500), Step(modes: 0x12000ef, hz: 1000), Step(modes: 0x12000ef, hz: 5000), Step(modes: 0x12000ef, hz: 6250), Step(modes: 0x12000ef, hz: 8330), Step(modes: 0x12000ef, hz: 9000), Step(modes: 0x12000ef, hz: 10000), Step(modes: 0x12000ef, hz: 12500), Step(modes: 0x12000ef, hz: 15000), Step(modes: 0x12000ef, hz: 20000), Step(modes: 0x12000ef, hz: 25000), Step(modes: 0x12000ef, hz: 30000), Step(modes: 0x12000ef, hz: 50000), Step(modes: 0x12000ef, hz: 100000)]),
        // Hamlib model 2019 (range_list1)
        "Kenwood TH-F6A": Entry(
            rx: [
                Range(start: 144000000, end: 146000000, modes: 0x20, lowPower: -1, highPower: -1, vfo: 0x1, ant: 0x1),
                Range(start: 430000000, end: 440000000, modes: 0x20, lowPower: -1, highPower: -1, vfo: 0x1, ant: 0x1),
                Range(start: 100000, end: 470000000, modes: 0x6f, lowPower: -1, highPower: -1, vfo: 0x2, ant: 0x3),
                Range(start: 470000000, end: 1300000000, modes: 0x61, lowPower: -1, highPower: -1, vfo: 0x2, ant: 0x1)],
            tx: [
                Range(start: 144000000, end: 146000000, modes: 0x20, lowPower: 50, highPower: 5000, vfo: 0x1, ant: 0x1),
                Range(start: 430000000, end: 440000000, modes: 0x20, lowPower: 50, highPower: 5000, vfo: 0x1, ant: 0x1)],
            steps: [Step(modes: 0x6f, hz: 5000), Step(modes: 0x6f, hz: 6250), Step(modes: 0x6f, hz: 8330), Step(modes: 0x6f, hz: 9000), Step(modes: 0x6f, hz: 10000), Step(modes: 0x6f, hz: 12500), Step(modes: 0x6f, hz: 15000), Step(modes: 0x6f, hz: 20000), Step(modes: 0x6f, hz: 25000), Step(modes: 0x6f, hz: 30000), Step(modes: 0x6f, hz: 50000), Step(modes: 0x6f, hz: 100000)]),
        // Hamlib model 2020 (range_list1)
        "Kenwood TH-F7E": Entry(
            rx: [
                Range(start: 144000000, end: 146000000, modes: 0x20, lowPower: -1, highPower: -1, vfo: 0x10000001, ant: 0x1),
                Range(start: 430000000, end: 440000000, modes: 0x20, lowPower: -1, highPower: -1, vfo: 0x10000001, ant: 0x1),
                Range(start: 100000, end: 470000000, modes: 0x6f, lowPower: -1, highPower: -1, vfo: 0x10000002, ant: 0x3),
                Range(start: 470000000, end: 1300000000, modes: 0x61, lowPower: -1, highPower: -1, vfo: 0x10000002, ant: 0x1)],
            tx: [
                Range(start: 144000000, end: 146000000, modes: 0x20, lowPower: 50, highPower: 5000, vfo: 0x10000001, ant: 0x1),
                Range(start: 430000000, end: 440000000, modes: 0x20, lowPower: 50, highPower: 5000, vfo: 0x10000001, ant: 0x1)],
            steps: [Step(modes: 0x6f, hz: 5000), Step(modes: 0x6f, hz: 6250), Step(modes: 0x6f, hz: 8330), Step(modes: 0x6f, hz: 9000), Step(modes: 0x6f, hz: 10000), Step(modes: 0x6f, hz: 12500), Step(modes: 0x6f, hz: 15000), Step(modes: 0x6f, hz: 20000), Step(modes: 0x6f, hz: 25000), Step(modes: 0x6f, hz: 30000), Step(modes: 0x6f, hz: 50000), Step(modes: 0x6f, hz: 100000)]),
        // Hamlib model 2034 (range_list1)
        "Kenwood TM-D710(G)": Entry(
            rx: [
                Range(start: 118000000, end: 470000000, modes: 0x200021, lowPower: -1, highPower: -1, vfo: 0x10000001, ant: 0x0),
                Range(start: 136000000, end: 174000000, modes: 0x200020, lowPower: -1, highPower: -1, vfo: 0x10000003, ant: 0x0),
                Range(start: 300000000, end: 524000000, modes: 0x200020, lowPower: -1, highPower: -1, vfo: 0x10000003, ant: 0x0),
                Range(start: 800000000, end: 1300000000, modes: 0x200020, lowPower: -1, highPower: -1, vfo: 0x10000002, ant: 0x0)],
            tx: [
                Range(start: 144000000, end: 146000000, modes: 0x200020, lowPower: 5000, highPower: 50000, vfo: 0x10000003, ant: 0x0),
                Range(start: 430000000, end: 440000000, modes: 0x200020, lowPower: 5000, highPower: 35000, vfo: 0x10000003, ant: 0x0)],
            steps: [Step(modes: 0x200021, hz: 5000), Step(modes: 0x200021, hz: 6250), Step(modes: 0x200021, hz: 8330), Step(modes: 0x200021, hz: 10000), Step(modes: 0x200021, hz: 12500), Step(modes: 0x200021, hz: 15000), Step(modes: 0x200021, hz: 20000), Step(modes: 0x200021, hz: 25000), Step(modes: 0x200021, hz: 30000), Step(modes: 0x200021, hz: 50000), Step(modes: 0x200021, hz: 100000)]),
        // Hamlib model 2035 (range_list1)
        "Kenwood TM-V71(A)": Entry(
            rx: [
                Range(start: 118000000, end: 470000000, modes: 0x200021, lowPower: -1, highPower: -1, vfo: 0x10000001, ant: 0x0),
                Range(start: 136000000, end: 174000000, modes: 0x200020, lowPower: -1, highPower: -1, vfo: 0x10000003, ant: 0x0),
                Range(start: 300000000, end: 524000000, modes: 0x200020, lowPower: -1, highPower: -1, vfo: 0x10000003, ant: 0x0),
                Range(start: 800000000, end: 1300000000, modes: 0x200020, lowPower: -1, highPower: -1, vfo: 0x10000002, ant: 0x0)],
            tx: [
                Range(start: 144000000, end: 146000000, modes: 0x200020, lowPower: 5000, highPower: 50000, vfo: 0x10000003, ant: 0x0),
                Range(start: 430000000, end: 440000000, modes: 0x200020, lowPower: 5000, highPower: 35000, vfo: 0x10000003, ant: 0x0)],
            steps: [Step(modes: 0x200021, hz: 5000), Step(modes: 0x200021, hz: 6250), Step(modes: 0x200021, hz: 8330), Step(modes: 0x200021, hz: 10000), Step(modes: 0x200021, hz: 12500), Step(modes: 0x200021, hz: 15000), Step(modes: 0x200021, hz: 20000), Step(modes: 0x200021, hz: 25000), Step(modes: 0x200021, hz: 30000), Step(modes: 0x200021, hz: 50000), Step(modes: 0x200021, hz: 100000)]),
    ]
}
