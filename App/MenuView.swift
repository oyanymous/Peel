import PeelKit
import SwiftUI

/// The Peel window opened from the menu bar icon.
struct MenuView: View {
    @Environment(AppModel.self) private var model
    var openSettings: () -> Void

    private let maxVisibleRows = 6

    var body: some View {
        @Bindable var model = model

        VStack(spacing: 0) {
            DropZone()
                .padding(12)

            Divider()

            HStack {
                Text("Format")
                Spacer()
                Picker("Format", selection: $model.format) {
                    ForEach(AudioFormat.allCases) { Text($0.displayName).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            if !model.jobs.isEmpty {
                Divider()
                jobList
            }

            Divider()

            HStack {
                FooterButton(title: "Settings…", action: openSettings)
                Spacer()
                FooterButton(title: "Quit") { NSApp.terminate(nil) }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
        }
        .frame(width: 280)
        .animation(.snappy(duration: 0.2), value: model.jobs.map(\.id))
    }

    @ViewBuilder
    private var jobList: some View {
        let rows = VStack(spacing: 0) {
            ForEach(model.jobs) { job in
                JobRow(job: job)
                    .transition(.opacity)
            }
        }
        .padding(.vertical, 4)

        if model.jobs.count > maxVisibleRows {
            ScrollView { rows }.frame(height: CGFloat(maxVisibleRows) * 30)
        } else {
            rows
        }
    }
}

/// A borderless text button like a menu item.
private struct FooterButton: View {
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 5).fill(hovering ? Color.primary.opacity(0.08) : .clear))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .onHover { hovering = $0 }
    }
}
