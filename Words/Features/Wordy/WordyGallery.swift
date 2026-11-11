#if DEBUG
import SwiftUI

/// Every state of Wordy at four sizes, in either theme — for looking at it and
/// for checking it by hand. Debug builds only (Window › Wordy Gallery).
struct WordyGallery: View {
    private enum Source: String, CaseIterable, Identifiable {
        case picker = "Picker"
        case driver = "Driver"
        var id: Self { self }
    }

    private enum Theme: String, CaseIterable, Identifiable {
        case system = "System", light = "Light", dark = "Dark"
        var id: Self { self }
    }

    @State private var picked: WordyState = .rest
    @State private var source: Source = .picker
    @State private var still = false
    @State private var theme: Theme = .system
    @State private var driver = WordyDriver()

    private var shown: WordyState { source == .picker ? picked : driver.state }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 16) {
                    Picker("Show", selection: $source) {
                        ForEach(Source.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 180)
                    Toggle("Reduce Motion", isOn: $still)
                    Picker("Theme", selection: $theme) {
                        ForEach(Theme.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 240)
                }
                if source == .picker {
                    Picker("State", selection: $picked) {
                        ForEach(WordyState.allCases) { Text(Self.title($0)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                } else {
                    HStack(spacing: 8) {
                        Text("Layer").foregroundStyle(.secondary)
                        Button("Idle") { driver.update(layer: .idle) }
                        Button("Thinking") { driver.update(layer: .thinking) }
                        Button("Talking") { driver.update(layer: .talking) }
                        Button("Failed") { driver.update(layer: .failed) }
                        Button("No Model") { driver.update(layer: .noModel) }
                        Divider().frame(height: 16)
                        Text("Reaction").foregroundStyle(.secondary)
                        Button("Happy") { driver.react(.happy) }
                        Button("Sympathy") { driver.react(.sympathy) }
                        Button("Greeting") { driver.react(.greeting) }
                        Divider().frame(height: 16)
                        Button("Sleep") { driver.sleep() }
                        Button("Wake") { driver.wake() }
                        Spacer()
                        Text("Now: \(Self.title(driver.state))").monospacedDigit()
                    }
                }
            }
            .padding(12)
            .background(.bar)

            HStack(alignment: .bottom, spacing: 36) {
                ForEach([CGFloat(300), 120, 40, 20], id: \.self) { size in
                    VStack(spacing: 6) {
                        WordyView(state: shown, size: size, still: still)
                        Text("\(Int(size)) pt").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .preferredColorScheme(theme == .system ? nil : (theme == .dark ? .dark : .light))
        .frame(minWidth: 980, minHeight: 560)
    }

    private static func title(_ state: WordyState) -> String {
        switch state {
        case .rest: "Rest"
        case .thinking: "Thinking"
        case .talking: "Talking"
        case .happy: "Happy"
        case .sympathy: "Sympathy"
        case .greeting: "Greeting"
        case .sleeping: "Sleeping"
        case .error: "Error"
        case .noModel: "No Model"
        }
    }
}
#endif
