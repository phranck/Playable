import SwiftUI

extension Color {
    /// Ground of a card without cover colors.
    static let cardGround = Color(rgb: 0x16181d)
    /// Running time in the compact Dynamic Island.
    static let islandClock = Color(rgb: 0xff6257)

    /// Creates an opaque sRGB color from 0xRRGGBB.
    init(rgb: UInt32) {
        let part = { (shift: UInt32) in Double((rgb >> shift) & 0xff) / 255 }
        self.init(.sRGB, red: part(16), green: part(8), blue: part(0))
    }
}

/// Still counterpart of the app's cover clouds. An extension cannot run the shader that draws the moving ones.
struct CardClouds: View {
    /// Up to four cover colors as 0xRRGGBB. An empty list leaves the plain ground.
    let colors: [UInt32]
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isLuminanceReduced) private var dimmed

    /// Center in unit coordinates and visible share of the longest distance to a corner.
    private static let clouds: [(center: UnitPoint, reach: Double)] = [
        (UnitPoint(x: 0.15, y: 0.8), 0.45), (UnitPoint(x: 0.75, y: 0.15), 0.45), (UnitPoint(x: 0.95, y: 0.95), 0.5)
    ]

    /// The app's clouds have 85 percent strength in the dark and half of it with Increase Contrast.
    private var veil: Double { contrast == .increased || dimmed ? 0.575 : 0.15 }

    var body: some View {
        if let ground = colors.first {
            GeometryReader { area in
                ZStack {
                    Color(rgb: ground)
                    ForEach(Self.clouds.indices, id: \.self) { index in
                        let cloud = Self.clouds[index]
                        let color = Color(rgb: colors[(index + 1) % colors.count])
                        RadialGradient(colors: [color, color.opacity(0)], center: cloud.center, startRadius: 0,
                                       endRadius: cloud.reach * Self.distance(from: cloud.center, in: area.size))
                    }
                    Color.black.opacity(veil)
                }
            }
        } else {
            Color.cardGround
        }
    }

    /// Distance from a cloud to the farthest corner.
    private static func distance(from center: UnitPoint, in size: CGSize) -> Double {
        hypot(max(center.x, 1 - center.x) * size.width, max(center.y, 1 - center.y) * size.height)
    }
}

/// Square cover from the App Group, or a placeholder of the same size.
struct CardCover: View {
    /// File name inside the shared folder.
    let name: String?
    /// Edge in points.
    let edge: CGFloat
    /// Kind of card the file belongs to.
    var folder = SharedCovers.playback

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
        guard let name, let file = folder.directory?.appending(path: name) else { return nil }
        return UIImage(contentsOfFile: file.path)
    }
}

/// Broadcast state in a colored capsule.
struct CardBadge: View {
    /// Translated capitals.
    let text: String
    /// Fill as 0xRRGGBB.
    let color: UInt32

    var body: some View {
        HStack(spacing: 5) {
            Circle().frame(width: 6, height: 6)
            Text(text).font(.system(size: 12, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .background(Color(rgb: color), in: .capsule)
        .accessibilityElement(children: .combine)
    }
}

/// Capsule behind the symbols and titles of the card.
struct CardButtonStyle: ButtonStyle {
    /// White with dark text for the only action of a card. Otherwise translucent.
    var isProminent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(isProminent ? Color(rgb: 0x111111) : .white)
            .frame(height: 36)
            .background(.white.opacity(opacity(isPressed: configuration.isPressed)), in: .capsule)
            .contentShape(.capsule)
    }

    /// A pressed button moves away from its resting strength in either look.
    private func opacity(isPressed: Bool) -> Double {
        if isProminent { return isPressed ? 0.75 : 1 }
        return isPressed ? 0.35 : 0.18
    }
}
