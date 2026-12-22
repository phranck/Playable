import AVKit
import MediaPlayer
import SwiftUI

/// A separate device executable. Launching it does not start discovery or playback.
@main struct RouteProbe: App {
    /// Receiver numbers and recovery values belong to the entire launch.
    @State private var probe = Probe()

    /// One diagnostic window owns the manual test.
    var body: some Scene {
        WindowGroup { ProbeScreen(probe: probe) }
    }
}

/// Separates system route selection from the direct sender to expose their different results.
private struct ProbeScreen: View {
    /// All presentations share the same process-local run.
    @Bindable var probe: Probe
    /// Stop discovery in the background without treating it as loss of a group member.
    @Environment(\.scenePhase) private var phase
    /// Reserve a standard touch target for the system picker.
    private static let controlSize: CGFloat = 44
    /// Deliver route changes on the main queue before updating the diagnostic screen.
    private static let routes = NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
        .receive(on: DispatchQueue.main)
    /// The detector reports a Boolean change independently of the selected route.
    private static let detection = NotificationCenter.default.publisher(for: .AVRouteDetectorMultipleRoutesDetectedDidChange)
        .receive(on: DispatchQueue.main)
    /// Read the initial level with the scene snapshot and then log only changes.
    private static let volume = AVAudioSession.sharedInstance().publisher(for: \.outputVolume, options: [.new])
        .receive(on: DispatchQueue.main)

    /// Only the operator can start either test or change a receiver's volume.
    var body: some View {
        List {
            Section("iOS") {
                Button(probe.detecting ? "Stop detection" : "Check system routes") {
                    probe.detect(!probe.detecting)
                }
                .disabled(probe.browsing || probe.busy || !probe.snapshot.members.isEmpty)
                if probe.detecting {
                    HStack {
                        SystemVolume()
                        RoutePicker(probe: probe).frame(width: Self.controlSize)
                    }
                    .frame(height: Self.controlSize)
                    Button("Read system state") { probe.recordSystem(.manual) }
                }
                Text(probe.system)
            }
            Section("Direct sender") {
                Button(probe.browsing ? "Stop discovery" : "Find receivers on the local network") {
                    probe.toggleBrowse()
                }
                .disabled(probe.detecting)
                Text("Saved levels are off. Reconnecting ignores previous saves.").foregroundStyle(.secondary)
                if probe.browsing {
                    Text("Connecting can interrupt another source.").foregroundStyle(.secondary)
                }
                ForEach(probe.receivers) { receiver in
                    if let number = probe.run.numbers[receiver.id], !probe.snapshot.members.contains(where: { $0.id == receiver.id }) {
                        Button("Connect \(receiver.name) (#\(number))") {
                            probe.send(.join(receiver))
                        }
                        .disabled(!receiver.supportsAirPlay2)
                    }
                }
                if probe.busy { ProgressView("Waiting for the sender") }
            }
            .disabled(probe.busy)
            if !probe.snapshot.members.isEmpty {
                Section("Confirmed members") {
                    Text("Levels are unconfirmed. Disconnect all and reconnect manually to compare a fresh reading.")
                        .foregroundStyle(.secondary)
                    Toggle("Allow one volume change", isOn: $probe.run.allowWrite)
                    ForEach(probe.snapshot.members) { member in
                        if let number = probe.run.numbers[member.id] {
                            Button("Remove receiver #\(number)") { probe.send(.leave(member.id)) }
                            if let error = member.readError {
                                Text("Volume read failed: \(String(describing: error))")
                            } else {
                                LevelTest(level: member.level, allowed: probe.run.allowWrite) { probe.write(member.id) }
                            }
                            if let original = probe.run.originals[member.id] {
                                Button("Reset #\(number) to \(original.formatted())") { probe.write(member.id, restoring: true) }
                                    .disabled(!probe.run.allowWrite)
                            }
                        }
                    }
                    if probe.snapshot.members.count > 1 {
                        Text("Group mean")
                        LevelTest(level: probe.snapshot.mean, allowed: probe.run.allowWrite) { probe.write(nil) }
                    }
                    Button("Read sender cache") { Task { await probe.refresh() } }
                    Button("Disconnect all") { probe.send(.close) }
                }
                .disabled(probe.busy)
            }
            Section("Events on this device") {
                Text(probe.log).textSelection(.enabled)
            }
        }
        .onChange(of: phase, initial: true) {
            if phase != .active { probe.run.allowWrite = false }
            if phase == .background {
                if probe.detecting { probe.detect(false) }
                if probe.browsing { probe.toggleBrowse() }
            }
            switch phase {
            case .active: probe.recordSystem(.active)
            case .inactive: probe.recordSystem(.inactive)
            case .background: probe.recordSystem(.background)
            @unknown default: probe.recordSystem(.unknownPhase)
            }
            if phase == .active { Task { await probe.refresh() } }
        }
        .onReceive(Self.routes) { event in
            /// Preserve the iOS reason code; picker dismissal alone does not establish a connection.
            let reason = event.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            probe.recordSystem(.routeChanged, routeReason: reason)
        }
        .onReceive(Self.detection) { _ in
            if probe.detecting { probe.recordSystem(.detectorChanged) }
        }
        .onReceive(Self.volume) { _ in
            probe.recordSystem(.volumeChanged)
        }
    }
}

/// Prevents test writes when a receiver has no reported level or is already silent.
private struct LevelTest: View {
    /// A known package level from zero to one, or `nil` for an unavailable reading.
    let level: Float?
    /// A separate authorization is required for every write.
    let allowed: Bool
    /// Requests exactly one decrease for the displayed member or group.
    let decrease: () -> Void

    /// Display the package scale directly so a reconnect can be compared with the last reading.
    var body: some View {
        if let level {
            Button("Lower volume from \(level.formatted())", action: decrease).disabled(!allowed || level <= 0)
        } else {
            Text("Volume unavailable").foregroundStyle(.secondary)
        }
    }
}

/// Leaves destination selection to the operating system.
private struct RoutePicker: UIViewRepresentable {
    /// Receives presentation events independently of actual route changes.
    let probe: Probe

    /// Builds the native control for audio routes.
    /// - Parameter context: SwiftUI's current representation context.
    /// - Returns: The system picker with observation enabled.
    func makeUIView(context: Context) -> AVRoutePickerView {
        /// The native picker owns its own selection and presentation.
        let picker = AVRoutePickerView()
        picker.delegate = context.coordinator
        return picker
    }

    /// Retains a delegate while the picker is on screen.
    /// - Returns: An observer for this probe's event log.
    func makeCoordinator() -> PickerObserver { PickerObserver(probe: probe) }

    /// SwiftUI has no selection to apply to the system control.
    /// - Parameters:
    ///   - view: The original route picker.
    ///   - context: SwiftUI's current representation context.
    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}

/// Records when the system presents and dismisses its list, including cancellation.
private final class PickerObserver: NSObject, AVRoutePickerViewDelegate {
    /// The same diagnostic model used for route notifications.
    private let probe: Probe

    /// Attaches to the window's model.
    /// - Parameter probe: The log that receives both presentation events.
    init(probe: Probe) { self.probe = probe }

    /// Records the route before the system presents its choices.
    /// - Parameter routePickerView: The originating system control.
    func routePickerViewWillBeginPresentingRoutes(_ routePickerView: AVRoutePickerView) {
        Task { @MainActor [probe] in probe.recordSystem(.pickerOpening) }
    }

    /// Records the route at dismissal without inferring success or refusal.
    /// - Parameter routePickerView: The originating system control.
    func routePickerViewDidEndPresentingRoutes(_ routePickerView: AVRoutePickerView) {
        Task { @MainActor [probe] in probe.recordSystem(.pickerClosed) }
    }
}

/// Exposes the user-controlled system volume without accessing private subviews.
private struct SystemVolume: UIViewRepresentable {
    /// Builds the system volume control for the current route.
    /// - Parameter context: SwiftUI's current representation context.
    /// - Returns: The native volume view.
    func makeUIView(context: Context) -> MPVolumeView { MPVolumeView() }

    /// The operating system manages the value throughout route changes.
    /// - Parameters:
    ///   - view: The original volume view.
    ///   - context: SwiftUI's current representation context.
    func updateUIView(_ view: MPVolumeView, context: Context) {}
}
