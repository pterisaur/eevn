import AppKit

// Writes an .iconset from the infinity icon SVGs that design/icon-infinity/draw.py makes.
// usage: swift scripts/appicon.swift <svg folder> <icon id, like blue-purple-red-light> <out.iconset>
// The small, solid drawing (<id>-small.svg) fills the 16 and 32 px slots (icon_16x16,
// icon_16x16@2x, icon_32x32); the full drawing fills every slot from 64 px up.
let a = CommandLine.arguments
guard a.count == 4 else { FileHandle.standardError.write("usage: appicon.swift <svg dir> <id> <out.iconset>\n".data(using: .utf8)!); exit(2) }
let dir = URL(fileURLWithPath: a[1]), id = a[2], out = URL(fileURLWithPath: a[3])
func load(_ name: String) -> NSImage {
    guard let i = NSImage(contentsOf: dir.appendingPathComponent(name)) else {
        FileHandle.standardError.write("missing \(name)\n".data(using: .utf8)!); exit(1)
    }
    return i
}
let big = load("\(id).svg"), small = load("\(id)-small.svg")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for (pt, scale) in [16, 32, 128, 256, 512].flatMap({ p in [(p, 1), (p, 2)] }) {
    let px = pt * scale
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    (px <= 32 ? small : big).draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    let name = "icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"
    try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
}
print("iconset \(id): small drawing at 16 and 32 px")
