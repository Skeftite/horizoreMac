import SwiftUI

// Small stand-ins for SwiftUI features newer than macOS 12 (Monterey), the oldest macOS Horizore runs on.

/// A label with its control, like `LabeledContent` (macOS 13): the title on the left, the control
/// filling the rest of the row.
struct LabeledRow<Content: View>: View {
    private let title: String
    private let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .fixedSize()
            content
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

extension View {
    /// The grouped form style on macOS 13 and later; the standard form style before that
    @ViewBuilder
    func groupedFormStyle() -> some View {
        if #available(macOS 13, *) {
            formStyle(.grouped)
        } else {
            self
        }
    }
}
