// Draws the app icon: the P of the in-app wordmark (`StudioWordmark`), in photo tiles on paper.
// The first tile is the darkest, the photo that is kept.
//
//   swiftc -o /tmp/make-app-icon scripts/make-app-icon.swift && /tmp/make-app-icon \
//     ios/Pixora/Assets.xcassets/AppIcon.appiconset/AppIcon.png
//
// The PNG is opaque (no alpha channel), as App Store Connect requires for the 1024 pt icon.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let paper = CGColor(srgbRed: 0.957, green: 0.949, blue: 0.933, alpha: 1)
let ink = CGColor(srgbRed: 0.106, green: 0.102, blue: 0.090, alpha: 1)
let tileInk = CGColor(srgbRed: 0.212, green: 0.208, blue: 0.196, alpha: 1)

let p = ["111.", "1..1", "1..1", "111.", "1...", "1..."]
let tile: CGFloat = 96
let gap: CGFloat = 13
let width = 4 * tile + 3 * gap
let height = 6 * tile + 5 * gap
// The bowl sits right of the stem, so the letter moves a little right to look centred.
let x0 = (CGFloat(size) - width) / 2 + 16
let y0 = (CGFloat(size) - height) / 2

let context = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
context.setFillColor(paper)
context.fill(CGRect(x: 0, y: 0, width: size, height: size))
for (row, line) in p.enumerated() {
    for (column, mark) in line.enumerated() where mark == "1" {
        // Core Graphics counts rows from the bottom.
        let rect = CGRect(
            x: x0 + CGFloat(column) * (tile + gap), y: y0 + CGFloat(5 - row) * (tile + gap), width: tile,
            height: tile)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: 18, cornerHeight: 18, transform: nil))
        context.setFillColor(row == 0 && column == 0 ? ink : tileInk)
        context.fillPath()
    }
}

let url = URL(fileURLWithPath: CommandLine.arguments[1])
let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination, context.makeImage()!, nil)
guard CGImageDestinationFinalize(destination) else { fatalError("Could not write \(url.path)") }
