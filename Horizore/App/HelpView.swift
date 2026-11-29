import SwiftUI

/// Quick-start guide shown on the first launch and from Help ▸ Horizore Help.
struct HelpView: View {
    var onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Welcome to Horizore")
                            .font(.largeTitle.bold())
                        Text("Explore a wormhole: a tunnel that joins two separate worlds. Walk into it, and push objects through it.")
                            .font(.title3)
                            .foregroundColor(.secondary)
                    }

                    section("What you see", symbol: "rectangle.3.group") {
                        row("1.circle.fill", .cyan, "Minimap 1 · POV1", "Your first-person view. Light really bends around the wormhole.")
                        row("map.fill", .orange, "Preview", "A map of the two worlds joined by a blue tunnel: the desert (B) above, the forest (A) below. The eyeballs are you (1) and the second view (2).")
                        row("2.circle.fill", .green, "Minimap 2 · POV2", "A second first-person view that starts in the other world. Control it just like the first one, to watch things arrive.")
                    }

                    section("Move around (Minimap 1)", symbol: "figure.walk") {
                        keyRow("W  A  S  D", "Walk forward, left, back and right")
                        keyRow("Q  E", "Fly down and up")
                        keyRow("Left-drag", "Fly around the wormhole while looking at it")
                        keyRow("Right-drag", "Look around from where you stand")
                        keyRow("Double-click", "Return to the start")
                        keyRow("Hover", "Both POV views work the same; the one under the pointer gets the keys")
                    }

                    section("Push an object through", symbol: "cube") {
                        step("Add a cube, sphere or cylinder with the + button in the toolbar.")
                        step("Click it in Minimap 1. Three arrows appear: red X, green Y and blue Z.")
                        step("Drag an arrow toward the wormhole, or type numbers in the Objects panel.")
                        step("When it gets close enough it falls through and shows up in the other world.")
                    }

                    section("Make it yours", symbol: "slider.horizontal.3") {
                        step("The sliders change the shape of the wormhole: how wide, how long and how sharp.")
                        step("Drag a minimap's title onto another to swap places, or drag the dividers to resize.")
                        step("Every action is also in the menu bar, with keyboard shortcuts.")
                    }
                }
                .padding(28)
            }

            Divider()

            HStack {
                Text("You can open this guide again from Help ▸ Horizore Help.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Button("Got it", action: onClose)
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
            .padding(16)
        }
        .frame(width: 560, height: 620)
    }

    private func section<Content: View>(_ title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol)
                .font(.headline)
            VStack(alignment: .leading, spacing: 8) {
                content()
            }
        }
    }

    private func row(_ symbol: String, _ color: Color, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundColor(color)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold())
                Text(detail).font(.subheadline).foregroundColor(.secondary)
            }
        }
    }

    private func keyRow(_ keys: String, _ meaning: String) -> some View {
        HStack(spacing: 12) {
            Text(keys)
                .font(.system(.subheadline, design: .monospaced).bold())
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.18)))
                .frame(width: 130, alignment: .leading)
            Text(meaning)
                .font(.subheadline)
        }
    }

    private func step(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "chevron.right.circle")
                .foregroundColor(.accentColor)
            Text(text)
                .font(.subheadline)
        }
    }
}

#Preview {
    HelpView(onClose: {})
}
