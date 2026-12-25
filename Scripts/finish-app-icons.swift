// Saves the pictures for `render-app-icons.sh` at their final size with 8 bits per color. The pictures from Icon
// Composer have 16 bits, twice the size without a visible gain. Every picture keeps its color profile.
//
// Reads one picture per line: source file, side in pixels, corner radius in relation to the side, target file.
// A radius of 0 belongs to a picture that already has the shape of an icon. Tabs separate the values.
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Ends the script with a message, so no incomplete set of pictures goes unnoticed.
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
    exit(1)
}

while let line = readLine() {
    let values = line.components(separatedBy: "\t")
    guard values.count == 4, let side = Int(values[1]), let corner = Double(values[2]) else { fail("Unreadable line: \(line)") }
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: values[0]) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil), let space = image.colorSpace,
          let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fail("Cannot read \(values[0]).") }
    let frame = CGRect(x: 0, y: 0, width: side, height: side)
    if corner > 0 {
        // The Home Screen uses the continuous curve, not circular corners.
        context.addPath(Path(roundedRect: frame, cornerRadius: corner * Double(side), style: .continuous).cgPath)
        context.clip()
    }
    context.interpolationQuality = .high
    context.draw(image, in: frame)
    guard let result = context.makeImage(),
          let file = CGImageDestinationCreateWithURL(URL(fileURLWithPath: values[3]) as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { fail("Cannot write \(values[3]).") }
    CGImageDestinationAddImage(file, result, nil)
    if !CGImageDestinationFinalize(file) { fail("Cannot write \(values[3]).") }
}
