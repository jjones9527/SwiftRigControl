import Foundation

/// Rigctld protocol definitions and command types.
///
/// The rigctld protocol is Hamlib's TCP-based rig control protocol, allowing remote
/// control of radio transceivers over a network connection. It supports two protocol modes:
/// - **Default Protocol**: Simple, minimal responses for machine-to-machine communication
/// - **Extended Response Protocol**: Verbose responses with command echo and return codes
///
/// ## Protocol Modes
///
/// ### Default Protocol
/// Commands are sent as single characters or long names prefixed with backslash.
/// Responses are minimal, containing only the requested data.
///
/// Example:
/// ```
/// Client: f\n
/// Server: 14230000\n
/// ```
///
/// ### Extended Response Protocol
/// Commands are echoed back with their long names, followed by response data,
/// and terminated with a return code (RPRT x).
///
/// Example:
/// ```
/// Client: \get_freq\n
/// Server: get_freq: 14230000\n
/// Server: RPRT 0\n
/// ```
public enum RigctldProtocol {
    /// Default TCP port for rigctld (Hamlib standard)
    public static let defaultPort: UInt16 = 4532

    /// Protocol response modes
    public enum ResponseMode {
        /// Default protocol - minimal responses
        case `default`

        /// Extended response protocol - verbose with return codes
        case extended
    }

    /// Return codes for `RPRT <n>` responses.
    ///
    /// **Raw values are canonical Hamlib `rig_errcode_e` codes**,
    /// negated (Hamlib returns errors as `-errcode`; the wire
    /// format writes them as-is).  See `hamlib/include/hamlib/rig.h`
    /// `enum rig_errcode_e`.  Aligning with Hamlib is not
    /// cosmetic — Hamlib's client-side `netrigctl` decodes the
    /// integer positionally against its own error-code table.  A
    /// mismatched value here shows up in the client as the wrong
    /// error string (e.g. sending `-10` when we meant "rejected"
    /// makes Hamlib log "Command performed, but arg truncated" —
    /// which is `RIG_ETRUNC`, not `RIG_ERJCTED`).
    ///
    /// macwinlink-releases#66 (v1.2.14 field report): every PTT
    /// toggle showed `rig_set_ptt returning(-10) Command performed,
    /// but arg truncated` in Direwolf's log because our `.rejected`
    /// was pre-v1.2.15 defined as -10.  The prior enum grew
    /// organically and inserted a SwiftRigControl-invented
    /// `.communicationError = -5` between `.notImplemented` and
    /// `.timeout`, shifting every subsequent value by one relative
    /// to Hamlib.  v1.2.15 aligns the raw values with Hamlib.
    public enum ReturnCode: Int, Sendable {
        /// `RIG_OK` — command succeeded.
        case ok = 0

        /// `RIG_EINVAL` — invalid parameter.
        case invalidParam = -1

        /// `RIG_ECONF` — invalid configuration.
        case invalidConfig = -2

        /// `RIG_ENOMEM` — memory shortage.
        case outOfMemory = -3

        /// `RIG_ENIMPL` — function not implemented, but will be.
        case notImplemented = -4

        /// `RIG_ETIMEOUT` — communication timed out.
        case timeout = -5

        /// `RIG_EIO` — I/O error, including open failed.  Also
        /// covers "socket / serial port unreachable" cases that
        /// previously used the SwiftRigControl-invented
        /// `.communicationError = -5`; that value collided with
        /// Hamlib's `ETIMEOUT` and has been removed.
        case ioError = -6

        /// `RIG_EINTERNAL` — internal Hamlib / library error.
        case internalError = -7

        /// `RIG_EPROTO` — protocol error.
        case protocolError = -8

        /// `RIG_ERJCTED` — command rejected by the rig.
        case rejected = -9

        /// `RIG_ETRUNC` — command performed, but arg truncated,
        /// result not guaranteed.  SwiftRigControl does not
        /// intentionally emit this; the case exists so external
        /// callers can decode it when parsing rigctld responses.
        case argTruncated = -10

        /// `RIG_ENAVAIL` — function not available on this radio.
        case notSupported = -11

        /// `RIG_ENTARGET` — VFO not targetable.
        case vfoNotTargetable = -12

        /// `RIG_BUSERROR` — error talking on the bus.
        case busError = -13

        /// `RIG_BUSBUSY` — collision on the bus.
        case busBusy = -14

        /// `RIG_EDEPRECATED` — function deprecated (Hamlib answers
        /// `set_trn` / `get_trn` with it).
        case deprecated = -18

        var description: String {
            "RPRT \(rawValue)"
        }
    }
}

/// Rigctld command types
///
/// Maps both single-character and long command names to unified command types.
/// This enables parsing of both compact and verbose command formats.
public enum RigctldCommand: Sendable, Equatable {
    // MARK: - Frequency Control

    /// Set frequency (F or \set_freq)
    case setFrequency(hz: UInt64)

    /// Get frequency (f or \get_freq)
    case getFrequency

    // MARK: - Mode Control

    /// Set mode (M or \set_mode)
    case setMode(mode: String, passband: Int?)

    /// Get mode (m or \get_mode)
    case getMode

    // MARK: - VFO Control

    /// Set VFO (V or \set_vfo)
    case setVFO(vfo: String)

    /// Get VFO (v or \get_vfo)
    case getVFO

    // MARK: - PTT Control

    /// Set PTT (T or \set_ptt)
    case setPTT(enabled: Bool)

    /// Get PTT (t or \get_ptt)
    case getPTT

    /// Read DCD/carrier status (`\get_dcd`), independent of PTT.
    case getDCD

    /// Write a receiver setting in its rigctld integer units.
    case setReceiverSetting(ReceiverSetting, value: Int, vfo: VFO)
    /// Query a receiver setting on an explicitly addressed receiver.
    case getReceiverSetting(ReceiverSetting, vfo: VFO)

    // MARK: - Split Operation

    /// Set split VFO (S or \set_split_vfo)
    case setSplitVFO(enabled: Bool, txVFO: String?)

    /// Get split VFO (s or \get_split_vfo)
    case getSplitVFO

    // MARK: - RIT / XIT

    /// Set the RIT offset in Hz (J or \set_rit). `0` resets RIT.
    case setRIT(hz: Int)

    /// Get the RIT offset in Hz (j or \get_rit)
    case getRIT

    /// Set the XIT offset in Hz (Z or \set_xit). `0` resets XIT.
    case setXIT(hz: Int)

    /// Get the XIT offset in Hz (z or \get_xit)
    case getXIT

    /// Set split frequency (I or \set_split_freq)
    case setSplitFrequency(hz: UInt64)

    /// Get split frequency (i or \get_split_freq)
    case getSplitFrequency

    /// Set split mode (X or \set_split_mode)
    case setSplitMode(mode: String, passband: Int?)

    /// Get split mode (x or \get_split_mode)
    case getSplitMode

    // MARK: - Power Control

    /// Convert power to milliwatts (2 or \power2mW)
    case power2mW(power: Double, frequency: UInt64, mode: String)

    /// Convert milliwatts to power (4 or \mW2power)
    case mW2power(powerMW: Int, frequency: UInt64, mode: String)

    // MARK: - Level Commands

    /// Set level (L or \set_level)
    /// Supports: AF, RF, SQL, PREAMP, ATT, RFPOWER, AGC, NB, NR,
    /// IF/IFFILTER, KEYSPD, CWPITCH.
    case setLevel(name: String, value: String)

    /// Get level (l or \get_level)
    /// Supports: AF, RF, SQL, PREAMP, ATT, RFPOWER, AGC, NB, NR,
    /// IF/IFFILTER, KEYSPD, CWPITCH, SWR, ALC, RFPOWER_METER,
    /// RFPOWER_METER_WATTS, COMP_METER, VD_METER, ID_METER.
    case getLevel(name: String)

    // MARK: - Radio parameters

    /// Set parameter (P or \set_parm): Hamlib `RIG_PARM_*` name and value.
    case setParm(name: String, value: String)

    /// Get parameter (p or \get_parm).
    case getParm(name: String)

    /// Select memory channel (E or \set_mem), Hamlib `rig_set_mem`.
    case setMem(channel: Int)

    /// Write a channel (H or \set_channel). `body` holds the value lines Hamlib
    /// reads after the command (rigctl_parse.c:1159); the parser leaves it empty
    /// and the server fills it from the connection once it knows the channel.
    case setChannel(target: String, body: [String])

    /// Read a channel or VFO state (h or \get_channel): `target` is a channel
    /// number or a VFO name, `readOnly` is Hamlib's second argument.
    case getChannel(target: String, readOnly: Int)

    /// Read the current memory channel (e or \get_mem).
    case getMem

    /// Set the radio clock (\set_clock): `local`, `utc` or an ISO timestamp.
    case setClock(String)

    /// Read the radio clock (\get_clock).
    case getClock

    // MARK: - Function toggles (Phase 4.5)

    /// Set a function bit (`U` or `\set_func`). SwiftRigControl
    /// currently supports `SBKIN` (semi break-in on/off) and
    /// `FBKIN` (full break-in on/off). Other Hamlib function bits
    /// return `.notImplemented`.
    case setFunc(name: String, enabled: Bool)
    /// Set a function with a multi-state integer value.
    case setFuncValue(name: String, value: Int)

    /// Get a function bit (`u` or `\get_func`). See `setFunc`
    /// for the supported names.
    case getFunc(name: String)

    // MARK: - Antenna (Phase 4.5)

    /// Set antenna (`Y` or `\set_ant`). The Hamlib signature is
    /// `set_ant <Antenna> [<Option>]`; IC-7600 and IC-7610 support an explicit
    /// RX antenna option of 0 or 1. Other radios accept zero and reject
    /// nonzero options until their routing is modeled.
    case setAntenna(antenna: Int, option: Int?)

    /// Sets antenna selection on an explicitly named receiver.
    case setAntennaForVFO(vfo: String, antenna: Int, option: Int?)

    /// Get antenna (`y` or `\get_ant`). The Hamlib signature is
    /// `get_ant <Antenna>` returning four fields; the input
    /// `antenna` acts as a hint to the radio when there are
    /// RX-only antennas.
    case getAntenna(antenna: Int)

    /// Reads antenna selection on an explicitly named receiver.
    case getAntennaForVFO(vfo: String, antenna: Int)

    // MARK: - Scanning (Phase 4.5)

    /// Start/stop a scan (`g` or `\scan`). Format: `scan <fct>
    /// <ch>`. `fct` is one of VFO / MEM / SLCT / PRIO / PROG /
    /// DELTA / STOP. `ch` (scan-channel hint) is parsed but
    /// ignored — `CATProtocol.startScan(_:)` doesn't model it.
    case scan(function: String, channel: Int)

    // MARK: - VFO operations (v1.1 parity)

    /// Perform a compound VFO operation (`G` or `\vfo_op`).
    /// `op` is the Hamlib token: CPY, XCHG, FROM_VFO, TO_VFO,
    /// MCL, UP, DOWN, BAND_UP, BAND_DOWN, TUNE, TOGGLE.
    case vfoOp(op: String)

    // MARK: - CW (Phase 4.5)

    /// Send a CW message (`b` or `\send_morse`).
    case sendMorse(text: String)

    /// Abort any CW message in flight (`\stop_morse`).
    case stopMorse

    // MARK: - Information Commands

    /// Dump radio capabilities (\dump_caps)
    case dumpCapabilities

    /// Dump current state (\dump_state)
    case dumpState

    /// Check VFO mode (\chk_vfo)
    case checkVFO

    /// Turn the connection's VFO-argument mode on or off (`\set_vfo_opt`).
    /// Handled by the server session, as rigctld keeps it per client.
    case setVFOOpt(Bool)

    // MARK: - Information and session (Milestone 2)

    /// Radio information string (`_` or `\get_info`).
    case getInfo

    /// Frequency, mode, passband, split and satellite mode of one VFO
    /// (`\get_vfo_info <VFO>`).
    case getVFOInfo(vfo: String)

    /// The VFOs the radio offers (`\get_vfo_list`).
    case getVFOList

    /// Set split TX frequency and mode together (`K` or `\set_split_freq_mode`).
    case setSplitFreqMode(hz: UInt64, mode: String, passband: Int?)

    /// Read split TX frequency and mode together (`k` or `\get_split_freq_mode`).
    case getSplitFreqMode

    /// Transceive (`A` / `a`, `\set_trn` / `\get_trn`): deprecated in
    /// Hamlib, which answers `RPRT -18`.
    case transceive(set: Bool)

    /// Client identification (`\client_version`); accepted and ignored.
    case clientVersion(String)

    /// The radio's modes and the nominal passband of each (`\get_modes`,
    /// rigctl_parse.c:3563 at 814b01163).
    case getModes

    /// Normal, narrow and wide passband of one mode
    /// (`\get_mode_bandwidths <Mode>`, rigctl_parse.c:3614 at 814b01163).
    case getModeBandwidths(mode: String)

    /// Raw bytes to the radio, and what it answers: `w` / `\send_cmd`
    /// (`reply` nil) and `W` / `\send_cmd_rx` (`reply` is a byte count or a
    /// `\0xNN` terminator), as Hamlib rigctld's `send_cmd`
    /// (rigctl_parse.c:6089 at 814b01163).
    ///
    /// On Icom radios the command is hex (`w xFE xFE x94 xE0 x03 xFD`); on
    /// Kenwood, Elecraft and Yaesu it is sent as typed (`w FA;`).
    ///
    /// - Warning: The bytes reach the radio unchecked. They can key the
    ///   transmitter (`w TX;`), change any setting or overwrite memories,
    ///   and the library's PTT tracking and state cache do not see them.
    ///   The bridge answers `RPRT -11` unless the server was created with
    ///   ``RigControlServer/allowsRawCommands`` set to `true`.
    case sendCommand(command: String, reply: String?)

    /// A Hamlib command recognised by name but not implemented by this
    /// bridge; answered with `RPRT -11` instead of an unknown-command error.
    case unsupported(name: String)

    // MARK: - Power State

    /// Set power state (\set_powerstat) — remote on/off
    case setPowerStat(on: Bool)

    /// Get power state (\get_powerstat)
    case getPowerStat

    // MARK: - Mode Lock

    /// Set the daemon-wide mode lock (`\set_lock_mode`).
    ///
    /// Hamlib rigctld stores this value for all clients and never sends it
    /// to the radio (`rigctl_parse.c:6550-6573`). Hamlib clients skip mode
    /// changes while it is non-zero.
    case setLockMode(Int)

    /// Read the daemon-wide mode lock (`\get_lock_mode`). Hamlib's
    /// `rig_set_mode` (`rig.c:2981`) queries this before every mode change.
    case getLockMode

    // MARK: - Protocol Control

    /// Set extended response protocol (\set_ext_response)
    case setExtendedResponse(enabled: Bool)

    /// Quit connection (q or \quit)
    case quit

    /// Long command name for the command
    var longName: String {
        switch self {
        case .setFrequency: return "set_freq"
        case .getFrequency: return "get_freq"
        case .setMode: return "set_mode"
        case .getMode: return "get_mode"
        case .setVFO: return "set_vfo"
        case .getVFO: return "get_vfo"
        case .setPTT: return "set_ptt"
        case .getPTT: return "get_ptt"
        case .getDCD: return "get_dcd"
        case .setReceiverSetting(let setting, _, _): return "set_" + setting.rawValue
        case .getReceiverSetting(let setting, _): return "get_" + setting.rawValue
        case .setSplitVFO: return "set_split_vfo"
        case .getSplitVFO: return "get_split_vfo"
        case .setRIT: return "set_rit"
        case .getRIT: return "get_rit"
        case .setXIT: return "set_xit"
        case .getXIT: return "get_xit"
        case .setSplitFrequency: return "set_split_freq"
        case .getSplitFrequency: return "get_split_freq"
        case .setSplitMode: return "set_split_mode"
        case .getSplitMode: return "get_split_mode"
        case .power2mW: return "power2mW"
        case .mW2power: return "mW2power"
        case .setLevel: return "set_level"
        case .getLevel: return "get_level"
        case .setParm: return "set_parm"
        case .getParm: return "get_parm"
        case .setMem: return "set_mem"
        case .getMem: return "get_mem"
        case .getChannel: return "get_channel"
        case .setChannel: return "set_channel"
        case .setClock: return "set_clock"
        case .getClock: return "get_clock"
        case .setFunc, .setFuncValue: return "set_func"
        case .getFunc: return "get_func"
        case .setAntenna, .setAntennaForVFO: return "set_ant"
        case .getAntenna, .getAntennaForVFO: return "get_ant"
        case .scan: return "scan"
        case .vfoOp: return "vfo_op"
        case .sendMorse: return "send_morse"
        case .stopMorse: return "stop_morse"
        case .setPowerStat: return "set_powerstat"
        case .getPowerStat: return "get_powerstat"
        case .setLockMode: return "set_lock_mode"
        case .getLockMode: return "get_lock_mode"
        case .dumpCapabilities: return "dump_caps"
        case .dumpState: return "dump_state"
        case .checkVFO: return "chk_vfo"
        case .setVFOOpt: return "set_vfo_opt"
        case .getInfo: return "get_info"
        case .getVFOInfo: return "get_vfo_info"
        case .getVFOList: return "get_vfo_list"
        case .setSplitFreqMode: return "set_split_freq_mode"
        case .getSplitFreqMode: return "get_split_freq_mode"
        case .transceive(let set): return set ? "set_trn" : "get_trn"
        case .clientVersion: return "client_version"
        case .getModes: return "get_modes"
        case .getModeBandwidths: return "get_mode_bandwidths"
        case .sendCommand(_, let reply): return reply == nil ? "send_cmd" : "send_cmd_rx"        case .unsupported(let name): return name
        case .setExtendedResponse: return "set_ext_response"
        case .quit: return "quit"
        }
    }
}
