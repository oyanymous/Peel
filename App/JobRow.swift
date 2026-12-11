import PeelKit
import SwiftUI

/// One file in the popover: name, status, and a thin progress line while it runs.
struct JobRow: View {
    @Environment(AppModel.self) private var model
    let job: ConversionJob
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(job.input.lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(job.state == .cancelled || job.state == .skipped ? .secondary : .primary)
                Spacer(minLength: 4)
                trailing
            }
            if case .running(let progress) = job.state {
                ProgressLine(value: progress)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(minHeight: 30)
        .background(hovering && job.state == .done ? Color.primary.opacity(0.05) : .clear)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { if job.state == .done { model.reveal(job) } }
        .help(help)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var trailing: some View {
        switch job.state {
        case .queued:
            hovering ? AnyView(iconButton("xmark", "Cancel") { model.cancel(job) })
                     : AnyView(status("Waiting"))
        case .running(let progress):
            hovering ? AnyView(iconButton("xmark", "Cancel") { model.cancel(job) })
                     : AnyView(status("\(Int(progress * 100))%"))
        case .done where job.usedFallbackFolder && !hovering:
            status("Saved to Music › Peel")
        case .done:
            Image(systemName: hovering ? "magnifyingglass" : "checkmark")
                .foregroundStyle(.secondary)
                .accessibilityLabel("Done")
        case .failed(let message):
            hovering ? AnyView(iconButton("xmark", "Dismiss") { model.dismiss(job) })
                     : AnyView(status(message).foregroundStyle(.red))
        case .skipped:
            status("Skipped")
        case .cancelled:
            status("Cancelled")
        }
    }

    private func status(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    private func iconButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 16, height: 16)
                .background(Circle().fill(Color.primary.opacity(0.1)))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .accessibilityLabel(label)
    }

    private var help: String {
        switch job.state {
        case .done where job.usedFallbackFolder:
            "The save folder can't be written to, so the audio went to Music › Peel. Click to show it."
        case .done: "Show \(job.output?.lastPathComponent ?? "file") in Finder"
        case .failed(let message): message
        case .skipped: "\(job.output?.lastPathComponent ?? "The file") already exists"
        default: job.input.path
        }
    }
}

/// A 2 pt progress bar.
struct ProgressLine: View {
    let value: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule().fill(Color.accentColor)
                    .frame(width: max(2, proxy.size.width * value))
            }
        }
        .frame(height: 2)
        .animation(.linear(duration: 0.3), value: value)
        .accessibilityElement()
        .accessibilityValue("\(Int(value * 100)) percent")
    }
}
