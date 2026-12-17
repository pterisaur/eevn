import XCTest
@testable import TaktiCore
import PaceCore

/// The Appearance preview's ends: its well-under bar (0.08 of the even share) is the palette's
/// first color exactly and its 1.6x bar the last color exactly, in every palette, light and dark,
/// by the same rule the real chart uses. Bars are the palette's colors with no fade or tint.
final class PalettePreviewTests: XCTestCase {
    func color(_ p: PaletteScheme, _ ratio: Double, dark: Bool) -> RGB {
        p.bar(height: Heights.colorHeight(ratio, originalShare: 1), line: Heights.colorLine, dark: dark)
    }

    func testPreviewEndsAreTheExactPaletteEnds() {
        for p in Palette.schemes {
            for dark in [false, true] {
                let e = p.ends(dark: dark)
                XCTAssertEqual(color(p, 0.08, dark: dark), e.blue, "\(p.id) dark \(dark) well under")
                XCTAssertEqual(color(p, 1.6, dark: dark), e.crimson, "\(p.id) dark \(dark) 1.6x")
                XCTAssertEqual(color(p, 1.0, dark: dark), e.neutral, "\(p.id) dark \(dark) on the share")
            }
        }
    }
}
