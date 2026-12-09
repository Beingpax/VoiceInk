import SwiftUI
import UniformTypeIdentifiers

struct CustomSoundSettingsView: View {
    @StateObject private var customSoundManager = CustomSoundManager.shared
    @State private var showingAlert = false
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var volumePopoverType: CustomSoundManager.SoundType?

    private enum SoundMenuSelection: Hashable {
        case none
        case builtIn(CustomSoundManager.BuiltInSound)
        case custom
    }

    var body: some View {
        Group {
            LabeledContent("Start Sound") {
                soundControls(for: .start)
            }

            LabeledContent("Stop Sound") {
                soundControls(for: .stop)
            }

            LabeledContent("Done Sound") {
                soundControls(for: .done)
            }

            LabeledContent("Error Sound") {
                soundControls(for: .error)
            }
        }
        .alert(alertTitle, isPresented: $showingAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage)
        }
    }

    @ViewBuilder
    private func soundControls(for type: CustomSoundManager.SoundType) -> some View {
        let selection = customSoundManager.soundSelection(for: type)
        let isCustom = selection.isCustom
        let fileName = customSoundManager.getSoundDisplayName(for: type)
        let isEnabled = selection.isEnabled

        HStack(spacing: 8) {
            Picker("Sound", selection: soundSelectionBinding(for: type)) {
                Text("None").tag(SoundMenuSelection.none)

                ForEach(CustomSoundManager.BuiltInSound.allCases) { sound in
                    Text(sound.displayName).tag(SoundMenuSelection.builtIn(sound))
                }

                if isCustom || fileName != nil {
                    Text(String(format: String(localized: "Custom: %@"), fileName ?? String(localized: "Custom"))).tag(
                        SoundMenuSelection.custom)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: 116, alignment: .trailing)
            .fixedSize()
            .help("Select sound")

            Button {
                SoundManager.shared.preview(type)
            } label: {
                Image(appSymbol: "play.fill")
            }
            .buttonStyle(.borderless)
            .disabled(!isEnabled)
            .help("Test")

            volumeButton(for: type, isEnabled: isEnabled)

            Button {
                selectSound(for: type)
            } label: {
                Image(appSymbol: "folder")
            }
            .buttonStyle(.borderless)
            .help("Choose")

            if !customSoundManager.isDefaultSelection(for: type) {
                Button {
                    if !isEnabled || isCustom {
                        customSoundManager.resetSoundToDefault(for: type)
                    } else {
                        customSoundManager.selectBuiltInSound(type.defaultBuiltInSound, for: type)
                    }
                } label: {
                    Image(appSymbol: "arrow.uturn.backward")
                }
                .buttonStyle(.borderless)
                .help("Reset")
            }
        }
    }

    private func volumeButton(for type: CustomSoundManager.SoundType, isEnabled: Bool) -> some View {
        let volume = customSoundManager.volume(for: type)

        return Button {
            volumePopoverType = type
        } label: {
            VolumeSlider.speakerImage
        }
        .buttonStyle(.borderless)
        .disabled(!isEnabled)
        .help("Volume")
        .accessibilityLabel("Volume")
        .accessibilityValue(Text(volume, format: .percent.precision(.fractionLength(0))))
        .popover(
            isPresented: Binding(
                get: { volumePopoverType == type },
                set: { if !$0, volumePopoverType == type { volumePopoverType = nil } }
            ),
            arrowEdge: .bottom
        ) {
            volumePopover(for: type)
        }
    }

    private func volumePopover(for type: CustomSoundManager.SoundType) -> some View {
        let volume = customSoundManager.volume(for: type)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(Self.title(for: type))
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 12)
                Text(volume, format: .percent.precision(.fractionLength(0)))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText(value: volume))
                    .animation(.snappy(duration: 0.2), value: volume)
            }

            VolumeSlider(
                volume: Binding(
                    get: { customSoundManager.volume(for: type) },
                    set: { customSoundManager.setVolume($0, for: type) }
                ),
                onEditingChanged: { if !$0 { SoundManager.shared.preview(type) } }
            )
            .accessibilityLabel("Volume")
        }
        .frame(width: 220)
        .padding(14)
    }

    private static func title(for type: CustomSoundManager.SoundType) -> String {
        switch type {
        case .start: String(localized: "Start Sound")
        case .stop: String(localized: "Stop Sound")
        case .done: String(localized: "Done Sound")
        case .error: String(localized: "Error Sound")
        }
    }

    private func soundSelectionBinding(for type: CustomSoundManager.SoundType) -> Binding<SoundMenuSelection> {
        Binding(
            get: {
                switch customSoundManager.soundSelection(for: type) {
                case .none:
                    return .none
                case .builtIn(let sound):
                    return .builtIn(sound)
                case .custom:
                    return .custom
                }
            },
            set: { selection in
                switch selection {
                case .none:
                    customSoundManager.selectNoSound(for: type)
                case .builtIn(let sound):
                    customSoundManager.selectBuiltInSound(sound, for: type)
                case .custom:
                    customSoundManager.useCustomSound(for: type)
                }
            }
        )
    }

    private func selectSound(for type: CustomSoundManager.SoundType) {
        let panel = NSOpenPanel()
        panel.title = String(format: String(localized: "Choose %@ Sound"), type.rawValue.capitalized)
        panel.message = String(localized: "Select an audio file")
        panel.allowedContentTypes = [
            UTType.audio,
            UTType.mp3,
            UTType.wav,
            UTType.aiff,
        ]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }

            Task { @MainActor in
                let result = await customSoundManager.setCustomSound(url: url, for: type)
                if case .failure(let error) = result {
                    alertTitle = "Invalid Audio File"
                    alertMessage = error.localizedDescription
                    showingAlert = true
                }
            }
        }
    }
}

#Preview {
    CustomSoundSettingsView()
        .frame(width: 400)
        .padding()
}
