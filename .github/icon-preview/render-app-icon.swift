// Usage: swift render-app-icon.swift <app> <output.png> light|dark <pixels>
// Draws the icon that macOS shows for <app>, as Finder gets it, in the given appearance.
import AppKit

let arguments = CommandLine.arguments
let app = arguments[1]
let output = URL(fileURLWithPath: arguments[2])
let appearance = NSAppearance(named: arguments[3] == "dark" ? .darkAqua : .aqua)!
let pixels = Int(arguments[4])!

let icon = NSWorkspace.shared.icon(forFile: app)
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                              samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                              bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
appearance.performAsCurrentDrawingAppearance {
    icon.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
}
NSGraphicsContext.restoreGraphicsState()
try bitmap.representation(using: .png, properties: [:])!.write(to: output)
print("Wrote \(output.path)")
