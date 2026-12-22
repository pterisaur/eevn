// Frames a README screenshot: rounded corners plus a soft drop shadow on a clear background.
// Usage: swift scripts/readme-frame.swift IN.png OUT.png RADIUS_PX
import AppKit

let a = CommandLine.arguments
guard a.count == 4, let src = NSImage(contentsOfFile: a[1]), let radius = Double(a[3]),
      let cg = src.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    print("usage: readme-frame IN OUT RADIUS"); exit(1)
}
let w = CGFloat(cg.width), h = CGFloat(cg.height), pad: CGFloat = 60
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(w + pad * 2), height: Int(h + pad * 2), bitsPerComponent: 8,
                    bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let rect = CGRect(x: pad, y: pad + 8, width: w, height: h)
let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -16), blur: 48, color: CGColor(gray: 0, alpha: 0.28))
ctx.addPath(path); ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fillPath()
ctx.restoreGState()
ctx.addPath(path); ctx.clip()
ctx.draw(cg, in: rect)
ctx.resetClip()
ctx.addPath(path); ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.12)); ctx.setLineWidth(1); ctx.strokePath()
let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
