import SwiftUI

extension Color {
    /// Ground of the card.
    static let cardGround = Color(rgb: 0x16181d)

    /// Creates an opaque sRGB color from 0xRRGGBB.
    init(rgb: UInt32) {
        let part = { (shift: UInt32) in Double((rgb >> shift) & 0xff) / 255 }
        self.init(.sRGB, red: part(16), green: part(8), blue: part(0))
    }
}

/// Square cover from the App Group, or a placeholder of the same size.
struct CardCover: View {
    /// File name inside the shared folder.
    let name: String?
    /// Edge in points.
    let edge: CGFloat

    var body: some View {
        content
            .frame(width: edge, height: edge)
            .clipShape(.rect(cornerRadius: edge / 6))
            .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        if let image {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            Color.white.opacity(0.18).overlay {
                Image(systemName: "mic.fill").font(.system(size: edge * 0.4)).foregroundStyle(.white.opacity(0.75))
            }
        }
    }

    private var image: UIImage? {
        guard let name, let file = SharedCovers.directory?.appending(path: name) else { return nil }
        return UIImage(contentsOfFile: file.path)
    }
}

/// White capsule with dark text for the only action of the card.
struct CardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(Color(rgb: 0x111111))
            .frame(height: 36)
            .background(.white.opacity(configuration.isPressed ? 0.75 : 1), in: .capsule)
            .contentShape(.capsule)
    }
}
