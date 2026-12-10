import Foundation

/// Main controller for amateur radio transceiver operations.
///
/// `RigController` provides a high-level interface for controlling amateur radio
/// transceivers.  It abstracts the underlying protocol details (CI-V, Elecraft,
/// Kenwood CAT, Yaesu CAT) and presents a consistent API across all supported
/// manufacturers and models.
///
/// ## Connection Lifecycle
///
/// Before issuing any command, you **must** call `connect()`.  Attempting to
/// read or set radio state without an active connection throws
/// `RigError.notConnected`.  When you are finished, call `disconnect()` to
/// cleanly close the serial port and release resources.
///
/// `disconnect()` remains the right way to finish: it waits for any
/// command in flight, lets the protocol and transport do their shutdown
/// work (an Icom LAN session, for example, closes its streams with the
/// radio), and emits
/// `.connectionStateChanged(.disconnected)`. A controller that is simply
/// dropped still frees its serial port when it is deallocated, so a new
/// controller can open the same port, but it sends nothing to the radio
/// first and the release happens whenever the last reference goes away.
///
/// ```swift
/// let rig = try RigController(
///     radio: .Icom.ic9700(),
///     connection: .serial(path: "/dev/cu.IC9700", baudRate: 115200)
/// )
///
/// try await rig.connect()
/// defer { Task { await rig.disconnect() } }
///
/// try await rig.setFrequency(14_230_000, vfo: .a)
/// try await rig.setMode(.usb, vfo: .a)
/// try await rig.setPTT(true)
/// ```
///
/// ## Concurrency Model
///
/// `RigController` is declared as a Swift `actor`, which means:
/// - All stored mutable state is actor-isolated and therefore **thread-safe** by
///   default — no external synchronisation (locks, queues) is required.
/// - Operations are asynchronous. Actor isolation protects stored state, but
///   calls can interleave at suspension points; it does not make multi-command
///   radio transactions atomic. Coordinate concurrent direct callers when
///   their operations must not overlap.
///
/// ## State Cache and Cache Invalidation
///
/// `RigController` maintains an internal `RadioStateCache` to avoid redundant
/// serial-port round-trips.  Cached values have a time-to-live (TTL) of 500 ms
/// by default.  After the TTL expires the next read for that value will query
/// the radio hardware and refresh the cache.
///
/// In the following situations you may want to force a fresh read before the
/// TTL expires:
/// - After the operator physically changes a control on the front panel.
/// - After an external program or network controller modifies the radio state.
/// - During rapid polling loops where stale values are unacceptable.
///
/// Call `invalidateCache()` to immediately discard all cached state, ensuring
/// the next read for every value goes directly to the radio.
///
/// ## Radio-Specific Extensions
///
/// The ``vendorExtensions`` property returns a typed ``VendorExtensions``
/// enum carrying the concrete protocol actor for the radio's vendor.
/// Pattern-match to reach vendor-specific commands without a stringly-
/// typed cast:
///
/// ```swift
/// if case .icom(let icom) = await rig.vendorExtensions {
///     try await icom.setAttenuator(6)
/// }
/// ```
///
/// For unusual cases the typed enum doesn't cover (hardware validators,
/// custom test fixtures), use the ``rawProtocol`` escape hatch — but
/// be aware that anything reached through it is unversioned and may
/// change between releases.
///
/// - Warning: Vendor-specific commands are not portable across
///   manufacturers. Document which radio models your code targets.
public actor RigController {
    /// The radio being controlled
    public let radio: RadioDefinition

    /// The underlying CAT protocol implementation
    internal let proto: any CATProtocol

    /// Whether the controller is currently connected
    internal var connected: Bool = false

    // Shared by every rigctld handler using this controller. This gate
    // does not cover direct library calls or access through rawProtocol.
    internal var rigctldCommandInProgress = false
    internal var rigctldCommandWaiters: [CheckedContinuation<Void, Never>] = []

    internal func acquireRigctldCommand() async {
        if !rigctldCommandInProgress {
            rigctldCommandInProgress = true
            return
        }
        await withCheckedContinuation { rigctldCommandWaiters.append($0) }
    }

    internal func releaseRigctldCommand() {
        if rigctldCommandWaiters.isEmpty {
            rigctldCommandInProgress = false
        } else {
            rigctldCommandWaiters.removeFirst().resume()
        }
    }

    /// State cache for performance optimization
    ///
    /// Caches radio state values to reduce serial port queries and improve responsiveness.
    /// Cache entries expire after a configurable time period (default: 500ms).
    internal let stateCache = RadioStateCache()

    /// Active subscribers to the ``events`` stream. Keyed by UUID so
    /// individual subscribers can deregister on cancellation without
    /// scanning the collection.
    internal var eventSubscribers: [UUID: AsyncStream<RigStateEvent>.Continuation] = [:]

    /// Most recent connection state. Replayed to new subscribers so
    /// SwiftUI views that subscribe after `connect()` still see the
    /// right initial value.
    internal var connectionState: ConnectionState = .disconnected

    /// Active per-field polling tasks (Phase 2.2). Keyed by field
    /// name so individual fields can be retuned without restarting
    /// the entire poller. Empty when polling is stopped.
    internal var pollingTasks: [String: Task<Void, Never>] = [:]

    /// Active connection-health monitor task (Phase 2.3). `nil`
    /// when the monitor is stopped.
    internal var healthMonitorTask: Task<Void, Never>?

    /// Releases what a controller dropped without ``disconnect()`` still
    /// holds: background tasks are cancelled and ``events`` streams
    /// finish. The transport is released with the protocol, and
    /// ``IOKitSerialPort`` closes its descriptor (and so its exclusive
    /// claim on the port) in its own `deinit`. Nothing is sent to the
    /// radio from here.
    deinit {
        for task in pollingTasks.values {
            task.cancel()
        }
        healthMonitorTask?.cancel()
        for continuation in eventSubscribers.values {
            continuation.finish()
        }
    }

    /// Initializes a new rig controller.
    ///
    /// - Parameters:
    ///   - radio: The radio definition (e.g., .Icom.ic9700)
    ///   - connection: How to connect to the radio
    ///
    /// - Throws: `RigError.unsupportedOperation` if an invalid connection type is specified
    public init(radio: RadioDefinition, connection: ConnectionType) throws {
        self.radio = radio

        // Create the appropriate transport. For .mock, we hand the
        // radio's protocolFactory a MockSerialTransport — for a dummy
        // radio that transport is a no-op (DummyCATProtocol ignores
        // it), and for a real radio it lets you script byte-level
        // responses for protocol testing.
        let transport: any SerialTransport
        switch connection {
        case .serial(let path, let baudRate):
            let config = Self.buildSerialConfiguration(
                radio: radio,
                path: path,
                baudRateOverride: baudRate
            )
            transport = IOKitSerialPort(configuration: config)

        case .tcp(let host, let port):
            transport = TCPSerialTransport(host: host, port: port)

        case .mock:
            transport = MockSerialTransport()
        }

        self.proto = radio.createProtocol(transport: transport)
    }

    /// Initializes a controller that talks through a transport you supply.
    ///
    /// Use this for transports that need more than a path or a host and
    /// port, such as ``IcomLANTransport`` (Icom radios over the network), and
    /// to inject a scripted transport in your own tests. The radio's
    /// ``CATProtocol`` is built on top of `transport` exactly as it is for the
    /// ``ConnectionType`` cases; the transport is opened by ``connect()``.
    ///
    /// ```swift
    /// let lan = try IcomLANConfiguration(host: "192.168.1.50", username: "user", password: "secret")
    /// let transport = try IcomLANTransport(configuration: lan, for: .Icom.ic9700())
    /// let rig = try RigController(radio: .Icom.ic9700(), transport: transport)
    /// try await rig.connect()
    /// ```
    ///
    /// - Parameters:
    ///   - radio: The radio definition.
    ///   - transport: The transport the radio's protocol will use.
    public init(radio: RadioDefinition, transport: any SerialTransport) throws {
        self.radio = radio
        self.proto = radio.createProtocol(transport: transport)
    }

    /// Builds the `SerialConfiguration` that a `.serial` connection
    /// would use for the given radio.
    ///
    /// Extracted so unit tests can verify that per-radio stop bits and
    /// flow-control settings survive the trip from `SerialDefaults`
    /// through `RigController.init` without opening a real serial
    /// port. Not part of the public API.
    internal static func buildSerialConfiguration(
        radio: RadioDefinition,
        path: String,
        baudRateOverride: Int?
    ) -> SerialConfiguration {
        let baudRate = baudRateOverride ?? radio.defaultBaudRate
        let d = radio.serialDefaults
        return SerialConfiguration(
            path: path,
            baudRate: baudRate,
            dataBits: 8,
            stopBits: d.stopBits,
            parity: d.parity,
            hardwareFlowControl: d.hardwareFlowControl,
            softwareFlowControl: d.softwareFlowControl
        )
    }

    // MARK: - Radio Information

    /// Gets the capabilities of the connected radio.
    public var capabilities: RigCapabilities {
        radio.capabilities
    }

    /// Gets the full name of the radio (manufacturer + model).
    public var radioName: String {
        radio.fullName
    }

    /// How thoroughly this radio has been validated against real hardware.
    ///
    /// SwiftRigControl ships definitions for many more radios than the
    /// maintainers own. Use this to tell users whether the radio they
    /// selected has been exercised against real hardware
    /// (``RadioDefinition/VerificationStatus/hardware``) or is
    /// definition-only (``RadioDefinition/VerificationStatus/definition``).
    public var verificationStatus: RadioDefinition.VerificationStatus {
        radio.verificationStatus
    }

    // MARK: - Radio-Specific Protocol Access

    /// Direct, type-erased access to the underlying CAT protocol
    /// actor. Use this as an explicit escape hatch when the
    /// typed ``vendorExtensions`` enum doesn't cover what you need.
    ///
    /// **Prefer ``vendorExtensions`` for most cases.** That returns
    /// a discriminated ``VendorExtensions`` enum carrying the
    /// concrete protocol actor for the radio's vendor — no
    /// stringly-typed `as?` cast required, and the compiler tells
    /// you when a new vendor case appears that your code hasn't
    /// handled.
    ///
    /// ## When to use `rawProtocol`
    ///
    /// - **Hardware validators** that touch every per-model method
    ///   (the `Tools/SwiftRigControlTools/` validators use it).
    /// - **Custom simulators or test fixtures** that need to reach
    ///   methods not exposed by any vendor extension.
    /// - **Debugging or one-off scripts** where the typed surface
    ///   is overkill.
    ///
    /// Anything reached through `rawProtocol` is unversioned — the
    /// surface may change between SwiftRigControl releases without
    /// a deprecation cycle. If you find yourself touching it from
    /// app code, consider opening an issue: it may belong on a
    /// trait protocol or as a curated vendor extension.
    ///
    /// ## Example
    ///
    /// ```swift
    /// // Almost always prefer:
    /// if case .icom(let icom) = await rig.vendorExtensions {
    ///     try await icom.setAttenuatorIC9700(.dB12)
    /// }
    ///
    /// // Escape hatch:
    /// let raw = await rig.rawProtocol
    /// // ... type-erased access, e.g. for a custom test fixture
    /// ```
    public var rawProtocol: any CATProtocol {
        proto
    }
}
