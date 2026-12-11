import SwiftUI

/// Dashed area to drop videos on. Clicking it opens a file picker.
struct DropZone: View {
    @Environment(AppModel.self) private var model
    @State private var targeted = false
    @State private var hovering = false

    var body: some View {
        let tint: Color = targeted ? .accentColor : .secondary
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        VStack(spacing: 6) {
            Image(systemName: model.setupError == nil ? "arrow.down" : "exclamationmark.triangle")
                .font(.system(size: 18, weight: .light))
            Text(model.setupError ?? "Drop videos here")
        }
        .foregroundStyle(tint)
        .frame(maxWidth: .infinity)
        .frame(height: 96)
        .background(shape.fill(targeted ? Color.accentColor.opacity(0.08)
                               : hovering ? Color.primary.opacity(0.03) : .clear))
        .overlay(shape.strokeBorder(tint.opacity(targeted ? 1 : 0.4),
                                    style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        .contentShape(shape)
        .onHover { hovering = $0 }
        .onTapGesture { model.chooseFiles() }
        .dropDestination(for: URL.self) { urls, _ in
            model.convert(urls)
            return true
        } isTargeted: {
            targeted = $0
        }
        .disabled(model.setupError != nil)
        .help("Drop videos here, or click to choose")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Drop videos here, or click to choose files")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.chooseFiles() }
    }
}
