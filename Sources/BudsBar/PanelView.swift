import AppKit
import BudsProtocol
import SwiftUI

private typealias ViewState<Value> = SwiftUI.State<Value>

struct PanelActions {
    var apply: ([Change]) -> Void
    var toggleProfile: (SoundProfile) -> Void
    var connect: () -> Void
    var disconnect: () -> Void
    var pair: () -> Void
    var cancelPairing: () -> Void
    var quit: () -> Void
}

struct LivePanel: View {
    @ObservedObject var buds: BudsConnection

    var body: some View {
        PanelView(status: buds.status, driver: buds.driver, state: buds.state, pending: buds.pending, problem: buds.problem, actions: PanelActions(
            apply: { $0.forEach(buds.apply) },
            toggleProfile: buds.toggle,
            connect: buds.connect,
            disconnect: buds.disconnect,
            pair: buds.pair,
            cancelPairing: buds.cancelPairing,
            quit: { NSApp.terminate(nil) }
        ))
    }
}

struct PanelView: View {
    private static let cornerRadius: CGFloat = 22
    static let width: CGFloat = 340
    static let animationDuration: TimeInterval = 0.15

    let status: BudsConnection.Status
    let driver: (any BudsDriver)?
    let state: BudsState
    var pending: [Setting: Change] = [:]
    let problem: String?
    let actions: PanelActions

    @AppStorage("ShowsStrength") private var showsStrength = true
    @AppStorage("ShowsSoundProfiles") private var showsSoundProfiles = false
    @ViewState private var clickedProfile: SoundProfile?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HeaderView(name: driver?.name ?? "Buds Bar", status: status, battery: state.battery)
            if let hint {
                Text(hint)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)
            }
            PanelDivider()
            if status == .ready {
                if supports(.noiseMode) || !profiles.isEmpty {
                    VStack(spacing: 8) {
                        if supports(.noiseMode) {
                            noiseModes
                            strengthCard
                        }
                        if !profiles.isEmpty { soundProfilesCard }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 2)
                    PanelDivider()
                }
                if supports(.ultraBass) {
                    BassRow(bass: state.ultraBass, isLoading: pending[.ultraBass] != nil) { actions.apply([.ultraBass($0)]) }
                    PanelDivider()
                }
                if supports(.lowLag) || supports(.spatialAudio) || supports(.inEarDetection) {
                    toggles
                    PanelDivider()
                }
            }
            connectionSection
        }
        .padding(.vertical, 8)
        .frame(width: Self.width)
        .modifier(PanelSurface(cornerRadius: Self.cornerRadius))
        .animation(.panel, value: showsStrength)
        .animation(.panel, value: showsSoundProfiles)
    }

    private func supports(_ setting: Setting) -> Bool { driver?.settings.contains(setting) == true }

    private var hint: String? {
        if let problem { return problem }
        if status == .ready, driver?.isExperimental == true {
            return "Experimental: support for this model has not been tested on real buds yet."
        }
        guard status == .notPaired || status == .searching else { return nil }
        return "To pair: open the case with the buds in it and hold its button for 3 seconds."
    }

    // MARK: Noise

    private var strength: NoiseStrength { state.noiseStrength ?? .high }

    private var isCancelling: Bool {
        if case .cancelling = state.noiseMode { true } else { false }
    }

    /// The mode that the buds have been asked for but have not confirmed.
    private var pendingMode: NoiseMode? {
        if case .noiseMode(let mode) = pending[.noiseMode] { mode } else { nil }
    }

    private var pendingStrength: NoiseStrength? {
        if case .cancelling(let strength) = pendingMode { strength } else { nil }
    }

    private var noiseModes: some View {
        HStack(spacing: 8) {
            ModeButton(title: "Normal", icon: "person.fill", isSelected: state.noiseMode == .normal, isLoading: pendingMode == .normal) {
                actions.apply([.noiseMode(.normal)])
            }
            ModeButton(title: "Noise Cancelling", icon: "person.crop.circle", isSelected: isCancelling,
                       isLoading: pendingStrength != nil && !isCancelling) {
                actions.apply([.noiseMode(.cancelling(strength))])
            }
            ModeButton(title: "Transparency", icon: "person.wave.2.fill", isSelected: state.noiseMode == .transparency,
                       isLoading: pendingMode == .transparency) {
                actions.apply([.noiseMode(.transparency)])
            }
        }
        .allowsHitTesting(pendingMode == nil)
        .disabled(state.noiseMode == nil)
    }

    private var strengthCard: some View {
        CollapsibleCard(title: "Noise Cancelling Strength", icon: "cellularbars", isExpanded: $showsStrength) {
            HStack(spacing: 2) {
                ForEach(NoiseStrength.allCases, id: \.self) { option in
                    SegmentButton(title: option.title, isSelected: option == strength,
                                  isLoading: option == pendingStrength && option != strength,
                                  isFirst: option == NoiseStrength.allCases.first,
                                  isLast: option == NoiseStrength.allCases.last) {
                        actions.apply([.noiseMode(.cancelling(option))])
                    }
                }
            }
            .allowsHitTesting(pendingMode == nil)
        }
        .disabled(state.noiseMode == nil)
    }

    // MARK: Sound

    private var profiles: [SoundProfile] {
        SoundProfile.allCases.filter { driver?.soundProfiles[$0] != nil }
    }

    private var isChangingEqualizer: Bool {
        pending[.equalizerPreset] != nil || pending[.equalizerCurve] != nil
    }

    private var soundProfilesCard: some View {
        CollapsibleCard(title: "Sound Profiles", icon: "slider.vertical.3", isExpanded: $showsSoundProfiles) {
            HStack(spacing: 0) {
                ForEach(profiles, id: \.self) { profile in
                    SoundProfileButton(profile: profile, isSelected: driver?.soundProfile(in: state) == profile,
                                       isLoading: isChangingEqualizer && clickedProfile == profile) {
                        clickedProfile = profile
                        actions.toggleProfile(profile)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .allowsHitTesting(!isChangingEqualizer)
        }
        .disabled(state.equalizerPreset == nil)
    }

    private var toggles: some View {
        VStack(spacing: 0) {
            if supports(.lowLag) { toggle("Low Lag Mode", icon: "bolt.fill", isOn: state.lowLag) { .lowLag($0) } }
            if supports(.spatialAudio) { toggle("Spatial Audio", icon: "move.3d", isOn: state.spatialAudio) { .spatialAudio($0) } }
            if supports(.inEarDetection) { toggle("In-ear Detection", icon: "ear", isOn: state.inEarDetection) { .inEarDetection($0) } }
        }
    }

    /// Disabled until the buds have reported the setting.
    private func toggle(_ title: String, icon: String, isOn: Bool?, change: @escaping (Bool) -> Change) -> some View {
        let isLoading = pending[change(true).setting] != nil
        return PanelRow(title, icon: icon) {
            actions.apply([change(isOn != true)])
        } trailing: {
            Checkbox(isOn: isOn == true).loading(isLoading)
        }
        .allowsHitTesting(!isLoading)
        .disabled(isOn == nil)
        .accessibilityValue(isOn == true ? "On" : "Off")
    }

    // MARK: Connection

    private var connectionSection: some View {
        VStack(spacing: 0) {
            switch status {
            case .notAllowed:
                PanelRow("Open Bluetooth Privacy Settings", icon: "hand.raised") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")!)
                }
            case .notPaired:
                PanelRow("Pair Buds", icon: "plus.circle", action: actions.pair)
            case .searching:
                PanelRow("Cancel Pairing", icon: "xmark.circle", action: actions.cancelPairing)
            case .waitingForControls, .ready:
                PanelRow("Disconnect", icon: "personalhotspot.slash", action: actions.disconnect)
            case .starting, .bluetoothOff, .disconnected, .connecting, .disconnecting:
                PanelRow("Connect", icon: "personalhotspot", action: actions.connect)
                    .disabled(status != .disconnected)
            }
            PanelRow("Quit", icon: "rectangle.portrait.and.arrow.right", action: actions.quit) {
                Text("⌘ Q").font(.system(size: 12)).foregroundStyle(.tertiary)
            }
            .keyboardShortcut("q")
        }
    }
}

// MARK: - Header

private struct HeaderView: View {
    let name: String
    let status: BudsConnection.Status
    let battery: Battery?

    var body: some View {
        // Three batteries leave less room for the name.
        let isTight = cells.count > 2
        HStack(spacing: isTight ? 9 : 14) {
            Image(systemName: "earbuds")
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(LinearGradient(colors: [Color(nsColor: .secondaryLabelColor), Color(nsColor: .labelColor)], startPoint: .top, endPoint: .bottom))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.system(size: 14, weight: .semibold))
                Label(status.title, systemImage: status.symbol)
                    .labelStyle(StatusLabelStyle(isBusy: status.isBusy))
                    .foregroundStyle(status.color)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if !cells.isEmpty {
                Rectangle().fill(.primary.opacity(0.22)).frame(width: 1, height: 32)
                HStack(spacing: isTight ? 6 : 12) {
                    ForEach(cells, id: \.part) { BatteryRing(part: $0.part, cell: $0.cell) }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 4)
        .padding(.bottom, 10)
    }

    private var cells: [(part: Battery.Part, cell: Battery.Cell)] {
        Battery.Part.allCases.compactMap { part in battery?.cells[part].map { (part, $0) } }
    }
}

private struct StatusLabelStyle: LabelStyle {
    let isBusy: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.font(.system(size: 13)).loading(isBusy)
            configuration.title.font(.system(size: 12))
        }
    }
}

private struct BatteryRing: View {
    let part: Battery.Part
    let cell: Battery.Cell

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(.primary.opacity(0.16), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: CGFloat(cell.percent) / 100)
                    .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if cell.isCharging {
                    Image(systemName: "bolt.fill").font(.system(size: 9))
                } else {
                    Text(part.letter).font(.system(size: 9, weight: .semibold))
                }
            }
            .frame(width: 25, height: 25)
            Text("\(cell.percent)%").font(.system(size: 9.5)).monospacedDigit()
        }
        .frame(minWidth: 30)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(part.title) battery")
        .accessibilityValue("\(cell.percent)%\(cell.isCharging ? ", charging" : "")")
    }

    private var color: Color {
        switch cell.percent {
        case ...15: .red
        case ...50: .orange
        default: .green
        }
    }
}

// MARK: - Rows

private struct PanelRow<Trailing: View>: View {
    private let title: String
    private let icon: String
    private let action: () -> Void
    private let trailing: Trailing

    @ViewState private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    init(_ title: String, icon: String, action: @escaping () -> Void,
         @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.icon = icon
        self.action = action
        self.trailing = trailing()
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                RowIcon(name: icon)
                Text(title).font(.system(size: 13))
                Spacer()
                trailing
            }
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .frame(height: 26)
            .contentShape(Rectangle())
            .background {
                if isHovered && isEnabled {
                    Color.clear
                        .controlSurface(RoundedRectangle(cornerRadius: 9, style: .continuous), isSelected: false, isHovered: true)
                        .opacity(0.6)
                        .transition(.opacity)
                }
            }
            .animation(.panel, value: isHovered)
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.4)
        .onHover { isHovered = $0 }
        .padding(.horizontal, 10)
        .accessibilityLabel(title)
    }
}

private struct RowIcon: View {
    let name: String

    var body: some View {
        Image(systemName: name).font(.system(size: 13)).frame(width: 20)
    }
}

private struct Checkbox: View {
    let isOn: Bool

    var body: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(.white)
            .opacity(isOn ? 1 : 0)
            .frame(width: 17, height: 17)
            .controlSurface(RoundedRectangle(cornerRadius: 5, style: .continuous), isSelected: isOn, isHovered: false)
    }
}

private struct PanelDivider: View {
    var body: some View {
        Rectangle()
            .fill(.primary.opacity(0.16))
            .frame(height: 1)
            .padding(.horizontal, 18)
            .padding(.vertical, 6)
    }
}

// MARK: - Noise controls

private struct ModeButton: View {
    let title: String
    let icon: String
    let isSelected: Bool
    let isLoading: Bool
    let action: () -> Void

    @ViewState private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 17, weight: .medium)).frame(height: 20).loading(isLoading)
                Text(title).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
            }
            .foregroundStyle(isSelected ? .white : .primary)
            .padding(.horizontal, 5)
            .frame(maxWidth: .infinity, minHeight: 54)
            .contentShape(shape)
            .controlSurface(shape, isSelected: isSelected, isHovered: isHovered && isEnabled)
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.4)
        .onHover { isHovered = $0 }
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// One piece of a segmented track. Only the ends of the track are fully rounded.
private struct SegmentButton: View {
    let title: String
    let isSelected: Bool
    let isLoading: Bool
    let isFirst: Bool
    let isLast: Bool
    let action: () -> Void

    @ViewState private var isHovered = false

    var body: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: isFirst ? 12 : 3, bottomLeadingRadius: isFirst ? 12 : 3,
            bottomTrailingRadius: isLast ? 12 : 3, topTrailingRadius: isLast ? 12 : 3, style: .continuous)
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isSelected ? .white : .primary)
                .loading(isLoading)
                .frame(maxWidth: .infinity, minHeight: 24)
                .contentShape(shape)
                .controlSurface(shape, isSelected: isSelected, isHovered: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct CollapsibleCard<Content: View>: View {
    let title: String
    let icon: String
    @Binding var isExpanded: Bool
    @ViewBuilder let content: Content

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        VStack(spacing: 0) {
            Button { isExpanded.toggle() } label: {
                HStack(spacing: 12) {
                    RowIcon(name: icon)
                    Text(title).font(.system(size: 13))
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .frame(height: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            if isExpanded {
                content
                    .padding(.horizontal, 12)
                    .padding(.top, 2)
                    .padding(.bottom, 10)
                    .transition(.opacity)
            }
        }
        // Hides the part of the content that the card has not made room for yet.
        .clipShape(shape)
        .modifier(CardSurface(shape: shape))
        .opacity(isEnabled ? 1 : 0.4)
    }
}

// MARK: - Sound controls

private struct SoundProfileButton: View {
    let profile: SoundProfile
    let isSelected: Bool
    let isLoading: Bool
    let action: () -> Void

    @ViewState private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                icon
                    .foregroundStyle(isSelected ? .white : .primary)
                    .loading(isLoading)
                    .frame(width: 37, height: 37)
                    .controlSurface(Circle(), isSelected: isSelected, isHovered: isHovered && isEnabled)
                Text(profile.title)
                    .font(.system(size: 10))
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.4)
        .onHover { isHovered = $0 }
        .accessibilityLabel(profile.title)
        .accessibilityAddTraits(isSelected ? [.isToggle, .isSelected] : .isToggle)
    }

    @ViewBuilder private var icon: some View {
        switch profile {
        case .standard: Image(systemName: "waveform").font(.system(size: 15, weight: .medium))
        case .bass: SineWave.icon
        case .treble: Image(systemName: "waveform.path").font(.system(size: 15, weight: .medium))
        }
    }
}

private struct SineWave: Shape {
    static var icon: some View {
        SineWave().stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round)).frame(width: 19, height: 10)
    }

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addLines((0...40).map { index in
                let fraction = CGFloat(index) / 40
                return CGPoint(x: rect.minX + rect.width * fraction,
                               y: rect.midY - rect.height / 2 * sin(fraction * 2 * .pi))
            })
        }
    }
}

private struct BassRow: View {
    let bass: UltraBass?
    let isLoading: Bool
    let onCommit: (UltraBass) -> Void

    /// The level being dragged to, kept until the buds report the change.
    @ViewState private var draft: Int?

    private var level: Int {
        if let draft { return draft }
        guard let bass, bass.isOn else { return 0 }
        return bass.level
    }

    var body: some View {
        HStack(spacing: 12) {
            RowIcon(name: "cellularbars")
            Text("Ultra Bass").font(.system(size: 13)).fixedSize()
            SteppedSlider(level: level, steps: UltraBass.levels.count, onDrag: { draft = $0 }, onCommit: commit)
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .loading(isLoading)
                .frame(width: 44, alignment: .trailing)
        }
        .padding(.leading, 20)
        .padding(.trailing, 18)
        .frame(height: 28)
        .opacity(bass == nil ? 0.4 : 1)
        .disabled(bass == nil)
        .allowsHitTesting(!isLoading)
        .onChange(of: bass) { draft = nil }
        .task(id: draft) {
            // If the buds never confirm, fall back to what they last reported.
            guard draft != nil, (try? await Task.sleep(for: .seconds(3))) != nil else { return }
            draft = nil
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ultra Bass")
        .accessibilityValue(title)
        .accessibilityAdjustableAction { direction in
            let next = level + (direction == .increment ? 1 : -1)
            if (0...UltraBass.levels.count).contains(next) { commit(next) }
        }
    }

    private var title: String { level == 0 ? "Off" : "Level \(level)" }

    private func commit(_ level: Int) {
        guard let bass else { return }
        draft = level
        onCommit(level == 0 ? UltraBass(isOn: false, rawLevel: bass.rawLevel) : UltraBass(level: level))
    }
}

private struct SteppedSlider: View {
    private static let knob: CGFloat = 17

    let level: Int
    let steps: Int
    let onDrag: (Int) -> Void
    let onCommit: (Int) -> Void

    var body: some View {
        GeometryReader { geometry in
            let travel = geometry.size.width - Self.knob
            ZStack(alignment: .leading) {
                HStack(spacing: 1.5) {
                    ForEach(1...steps, id: \.self) { step in
                        Rectangle().fill(step <= level ? Color.accentColor : .primary.opacity(0.2))
                    }
                }
                .frame(height: 6)
                .clipShape(Capsule())
                .padding(.horizontal, Self.knob / 2)
                Color.clear
                    .frame(width: Self.knob, height: Self.knob)
                    .modifier(KnobSurface())
                    .offset(x: travel * CGFloat(level) / CGFloat(steps))
            }
            .animation(.panel, value: level)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { onDrag(step(at: $0.location.x, travel: travel)) }
                    .onEnded { onCommit(step(at: $0.location.x, travel: travel)) }
            )
        }
    }

    private func step(at x: CGFloat, travel: CGFloat) -> Int {
        let fraction = (x - Self.knob / 2) / max(travel, 1)
        return min(max(Int((fraction * CGFloat(steps)).rounded()), 0), steps)
    }
}

// MARK: - Loading

/// Swaps the content for a spinner. Short waits show nothing, because a flash is more distracting.
private struct Loading: ViewModifier {
    let isLoading: Bool

    @ViewState private var showsSpinner = false

    func body(content: Content) -> some View {
        content
            .opacity(showsSpinner ? 0 : 1)
            .overlay {
                if showsSpinner { ProgressView().controlSize(.small).transition(.opacity) }
            }
            .animation(.panel, value: showsSpinner)
            .task(id: isLoading) {
                if isLoading, (try? await Task.sleep(for: .milliseconds(150))) == nil { return }
                showsSpinner = isLoading
            }
    }
}

private extension View {
    func loading(_ isLoading: Bool) -> some View {
        modifier(Loading(isLoading: isLoading))
    }
}

// MARK: - Surfaces

// Liquid Glass needs macOS 26. Earlier versions get flat fills with the same shapes.

private struct PanelSurface: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26, *) {
            content.glassEffect(.regular.tint(.panelTint), in: shape)
        } else {
            content
                .background(Color.panelTint)
                .background(BlurredBackground())
                .clipShape(shape)
                .overlay { shape.strokeBorder(.primary.opacity(0.16)) }
        }
    }
}

private struct CardSurface<S: InsettableShape>: ViewModifier {
    let shape: S

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content
                .background(.primary.opacity(0.05), in: shape)
                .overlay { shape.strokeBorder(.primary.opacity(0.12)) }
        }
    }
}

private struct ControlSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    let isSelected: Bool
    let isHovered: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.regular.tint(tint).interactive(), in: shape)
        } else {
            content
                .background(isSelected ? Color.accentColor : .primary.opacity(isHovered ? 0.10 : 0.07), in: shape)
                .overlay { shape.strokeBorder(isSelected ? Color.white.opacity(0.35) : .primary.opacity(0.14)) }
        }
    }

    private var tint: Color? {
        if isSelected { return .accentColor }
        return isHovered ? .primary.opacity(0.05) : nil
    }
}

private struct KnobSurface: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.background(.white.opacity(0.75), in: Circle()).glassEffect(.regular.interactive(), in: Circle())
        } else {
            content.background { Circle().fill(.white).shadow(color: .black.opacity(0.4), radius: 1.5, y: 0.5) }
        }
    }
}

private extension View {
    func controlSurface(_ shape: some InsettableShape, isSelected: Bool, isHovered: Bool) -> some View {
        modifier(ControlSurface(shape: shape, isSelected: isSelected, isHovered: isHovered))
            .animation(.panel, value: isSelected)
            .animation(.panel, value: isHovered)
    }
}

private struct BlurredBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

private extension Animation {
    static let panel = Animation.easeOut(duration: PanelView.animationDuration)
}

private extension Color {
    /// Navy over the dark material, close to plain white over the light one.
    static let panelTint = dynamic(light: NSColor(white: 1, alpha: 0.2),
                                   dark: NSColor(red: 0.13, green: 0.16, blue: 0.24, alpha: 0.35))
    static let statusGreen = dynamic(light: NSColor(red: 0.10, green: 0.50, blue: 0.20, alpha: 1),
                                     dark: NSColor(red: 0.55, green: 0.86, blue: 0.60, alpha: 1))

    private static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light })
    }
}

private extension NoiseStrength {
    var title: String {
        switch self {
        case .low: "Low"
        case .mid: "Mid"
        case .high: "High"
        case .adaptive: "Adaptive"
        }
    }
}

private extension SoundProfile {
    var title: String {
        switch self {
        case .standard: "Standard"
        case .bass: "Bass"
        case .treble: "Treble"
        }
    }
}

private extension Battery.Part {
    var title: String {
        switch self {
        case .left: "Left"
        case .right: "Right"
        case .chargingCase: "Case"
        }
    }

    var letter: String { String(title.prefix(1)) }
}

private extension BudsConnection.Status {
    var title: String {
        switch self {
        case .starting: "Starting…"
        case .notAllowed: "Bluetooth access is off"
        case .bluetoothOff: "Bluetooth is off"
        case .notPaired: "Not paired"
        case .searching: "Searching…"
        case .disconnected: "Disconnected"
        case .connecting: "Connecting…"
        case .waitingForControls: "Loading settings…"
        case .ready: "Connected"
        case .disconnecting: "Disconnecting…"
        }
    }

    var symbol: String {
        switch self {
        case .ready: "checkmark.circle.fill"
        case _ where isBusy: "ellipsis.circle.fill"
        default: "minus.circle.fill"
        }
    }

    var isBusy: Bool {
        switch self {
        case .starting, .searching, .connecting, .waitingForControls, .disconnecting: true
        case .notAllowed, .bluetoothOff, .notPaired, .disconnected, .ready: false
        }
    }

    var color: Color {
        self == .ready ? .statusGreen : .secondary
    }
}
