import Foundation

extension RadioDefinition.DL2MAN {
    /// DL2MAN (tr)uSDX 3.5–29.7 MHz QRP transceiver over USB serial.
    ///
    /// Mirrors Hamlib model 2055 (`rigs/kenwood/trusdx.c`): one VFO, LSB, USB,
    /// CW, AM and FM, `ID020` identity, PTT and power-on. It is a different radio
    /// from ``RadioDefinition/Hamgeek/usdx``, whose firmware speaks a smaller
    /// subset. Not verified on hardware.
    ///
    /// ```swift
    /// let rig = try RigController(
    ///     radio: .DL2MAN.truSDX,
    ///     connection: .serial(path: "/dev/cu.usbserial-110")
    /// )
    /// try await rig.connect()
    /// try await rig.setFrequency(7_074_000, vfo: .a)
    /// try await rig.setMode(.usb, vfo: .a)
    /// ```
    public static let truSDX = RadioDefinition(
        manufacturer: .dl2man,
        model: "truSDX",
        defaultBaudRate: 115_200,
        capabilities: RadioCapabilitiesDatabase.DL2MAN.truSDX,
        protocolFactory: { TRUSDXProtocol(transport: $0) },
        preferredDataMode: .usb
    )
}
