import AppKit
import SwiftUI

struct MixerView: View {
    @ObservedObject var model: MixerModel

    var body: some View {
        VStack(spacing: 0) {
            if model.rows.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "speaker.slash")
                        .font(.system(size: 22))
                        .foregroundStyle(.secondary)
                    Text("Nothing has played yet")
                        .font(.system(size: 13, weight: .medium))
                    Text("Apps appear here as soon as they make sound.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
            } else {
                VStack(spacing: 4) {
                    ForEach(model.rows) { row in
                        AppRowView(model: model, row: row)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }

            OutputSection(model: model)
            footer
        }
        .frame(width: 330)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let message = model.statusMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Toggle("Launch at login", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
                .toggleStyle(.checkbox)
                .font(.caption)
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .keyboardShortcut("q")
            }
        }
        .padding(12)
    }
}

/// Two levels: the playback device's own volume (what the keyboard volume keys change) and a DBoss
/// master that scales every app on top of it.
private struct OutputSection: View {
    @ObservedObject var model: MixerModel

    var body: some View {
        let output = model.output
        let muted = output.muted ?? false
        let volume = output.volume ?? 1

        VStack(alignment: .leading, spacing: 10) {
            Text("OUTPUT")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(.secondary)

            LevelRow(
                symbol: "hifispeaker",
                title: output.name,
                subtitle: "Device volume",
                valueText: output.volume == nil ? "n/a" : muted ? "Muted" : percent(volume),
                value: Binding(get: { muted ? 0 : volume }, set: { model.setOutputVolume($0) }),
                sliderEnabled: output.volume != nil,
                muteState: output.muted,
                onToggleMute: { model.toggleOutputMute() }
            )

            LevelRow(
                symbol: "slider.horizontal.3",
                title: "Master",
                subtitle: "Scales all apps on top of the device volume",
                valueText: percent(model.master),
                value: Binding(get: { model.master }, set: { model.setMaster($0) }),
                sliderEnabled: true,
                muteState: nil,
                onToggleMute: {}
            )
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5))
        .overlay(alignment: .top) { Divider() }
        .overlay(alignment: .bottom) { Divider() }
    }

    private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }
}

private struct LevelRow: View {
    let symbol: String
    let title: String
    let subtitle: String
    let valueText: String
    @Binding var value: Double
    let sliderEnabled: Bool
    let muteState: Bool?
    let onToggleMute: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 16))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 1) {
                HStack {
                    Text(title)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                    Spacer()
                    Text(valueText)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(value: $value, in: 0...1)
                    .controlSize(.small)
                    .disabled(!sliderEnabled)
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            if let muted = muteState {
                Button(action: onToggleMute) {
                    Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .foregroundStyle(muted ? Color.red : Color.secondary)
                        .frame(width: 20)
                }
                .buttonStyle(.borderless)
                .help(muted ? "Unmute" : "Mute")
            } else {
                Color.clear.frame(width: 20, height: 1)
            }
        }
    }
}

private struct AppRowView: View {
    @ObservedObject var model: MixerModel
    let row: MixerModel.Row

    var body: some View {
        let muted = model.isMuted(row.id)
        let volume = model.volume(for: row.id)

        HStack(spacing: 10) {
            icon
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 1) {
                HStack {
                    Text(row.name)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                    Spacer()
                    Text(muted ? "Muted" : "\(Int((volume * 100).rounded()))%")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { muted ? 0 : volume },
                        set: { model.setVolume($0, for: row.id) }
                    ),
                    in: 0...1
                )
                .controlSize(.small)
            }

            Button {
                model.toggleMute(row.id)
            } label: {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .foregroundStyle(muted ? Color.red : Color.secondary)
                    .frame(width: 20)
            }
            .buttonStyle(.borderless)
            .help(muted ? "Unmute" : "Mute")
        }
        .opacity(row.isPlaying ? 1 : 0.55)
    }

    @ViewBuilder
    private var icon: some View {
        if let image = row.icon {
            Image(nsImage: image).resizable().scaledToFit()
        } else {
            Image(systemName: "waveform")
                .font(.system(size: 16))
                .foregroundStyle(.secondary)
        }
    }
}
