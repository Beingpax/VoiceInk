import CoreAudio
import SwiftUI

struct OnboardingMicrophoneScreen: View {
    let contentMaxWidth: CGFloat
    let onBack: () -> Void
    let onContinue: () -> Void

    @ObservedObject private var audioDeviceManager = AudioDeviceManager.shared
    @State private var selectedDeviceUID: String?
    @State private var refreshIconRotation = 0.0

    private typealias MicrophoneDevice = (id: AudioDeviceID, uid: String, name: String)

    var body: some View {
        OnboardingStepScreen(
            stage: .microphone,
            contentMaxWidth: contentMaxWidth
        ) {
            microphoneList
        } bottomBar: {
            OnboardingBottomBar(
                leadingTitle: "Back",
                primaryTitle: "Continue",
                isPrimaryEnabled: selectedDevice != nil,
                onLeading: onBack,
                onPrimary: saveSelectionAndContinue
            )
        }
        .onAppear {
            refreshMicrophones(selectingIfNeeded: true)
            initializeSelectionIfNeeded()
        }
        .onChange(of: audioDeviceManager.availableDevices.map(\.uid)) { _, _ in
            ensureSelectionIsAvailable()
        }
    }

    private var microphoneList: some View {
        VStack(alignment: .leading, spacing: 10) {
            if devices.isEmpty {
                emptyState
            } else {
                listHeader

                // Shows every microphone when there's room, and scrolls only when there isn't.
                ViewThatFits(in: .vertical) {
                    deviceRows

                    ScrollView {
                        deviceRows
                    }
                    .scrollIndicators(.automatic)
                }
            }
        }
    }

    private var deviceRows: some View {
        VStack(spacing: 0) {
            ForEach(Array(devices.enumerated()), id: \.element.uid) { index, device in
                if index > 0 {
                    Divider()
                        .padding(.leading, 60)
                }
                microphoneRow(for: device)
            }
        }
        .appGroupedCard()
    }

    private var listHeader: some View {
        HStack {
            Text("Available Microphones")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(AppTheme.Text.secondary)

            Spacer()

            refreshButton
        }
        .padding(.horizontal, 6)
    }

    private func microphoneRow(for device: MicrophoneDevice) -> some View {
        let isSelected = selectedDeviceUID == device.uid

        return Button {
            selectedDeviceUID = device.uid
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(isSelected ? AppTheme.Text.primary : AppTheme.Text.secondary)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(AppTheme.Surface.controlActive))

                Text(device.name)
                    .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                    .foregroundColor(AppTheme.Text.primary)
                    .lineLimit(1)

                Spacer(minLength: 12)

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(AppTheme.Text.primary)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.15), value: isSelected)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "mic.slash")
                .font(.system(size: 22, weight: .semibold))
                .foregroundColor(AppTheme.Text.secondary)

            VStack(spacing: 4) {
                Text("No microphones found")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(AppTheme.Text.primary)

                Text("Connect a microphone or allow microphone access, then refresh.")
                    .font(.system(size: 13))
                    .foregroundColor(AppTheme.Text.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }

            refreshButton
        }
        .padding(22)
        .frame(maxWidth: .infinity)
        .background(AppGroupedCardBackground())
    }

    private var refreshButton: some View {
        Button {
            refreshMicrophones(selectingIfNeeded: false)
        } label: {
            Label {
                Text("Refresh")
                    .font(.system(size: 12, weight: .semibold))
            } icon: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .rotationEffect(.degrees(refreshIconRotation))
            }
            .foregroundColor(AppTheme.Text.secondary)
        }
        .buttonStyle(.plain)
        .help("Refresh Microphones")
    }

    private var devices: [MicrophoneDevice] {
        audioDeviceManager.availableDevices
    }

    private var selectedDevice: MicrophoneDevice? {
        guard let selectedDeviceUID else { return nil }
        return devices.first { $0.uid == selectedDeviceUID }
    }

    private func refreshMicrophones(selectingIfNeeded: Bool) {
        withAnimation(.easeInOut(duration: 0.2)) {
            refreshIconRotation += 360
        }

        audioDeviceManager.loadAvailableDevices {
            if selectingIfNeeded {
                initializeSelectionIfNeeded()
            } else {
                ensureSelectionIsAvailable()
            }
        }
    }

    private func initializeSelectionIfNeeded() {
        guard selectedDevice == nil else { return }

        if let savedDeviceID = audioDeviceManager.selectedDeviceID,
            let savedDevice = devices.first(where: { $0.id == savedDeviceID })
        {
            selectedDeviceUID = savedDevice.uid
            return
        }

        if let savedDeviceUID = UserDefaults.standard.selectedAudioDeviceUID,
            let savedDevice = devices.first(where: { $0.uid == savedDeviceUID })
        {
            selectedDeviceUID = savedDevice.uid
            return
        }

        if let defaultDeviceID = audioDeviceManager.getSystemDefaultDevice(),
            let defaultDevice = devices.first(where: { $0.id == defaultDeviceID })
        {
            selectedDeviceUID = defaultDevice.uid
            return
        }

        selectedDeviceUID = devices.first?.uid
    }

    private func ensureSelectionIsAvailable() {
        if selectedDevice == nil {
            selectedDeviceUID = nil
            initializeSelectionIfNeeded()
        }
    }

    private func saveSelectionAndContinue() {
        guard let selectedDevice else { return }
        guard audioDeviceManager.availableDevices.contains(where: { $0.uid == selectedDevice.uid }) else {
            selectedDeviceUID = nil
            refreshMicrophones(selectingIfNeeded: true)
            return
        }

        audioDeviceManager.selectDeviceAndSwitchToCustomMode(id: selectedDevice.id)

        DispatchQueue.main.async {
            onContinue()
        }
    }
}
