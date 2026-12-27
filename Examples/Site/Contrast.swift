// The website's example of "for every … there is …".
import Foundation
import PropertyTesting
import Testing

/// The WCAG contrast ratio of two grays from 0 (black) to 255 (white).
func contrast(_ a: Int, _ b: Int) -> Double {
    func luminance(_ gray: Int) -> Double {
        let c = Double(gray) / 255
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    let (x, y) = (luminance(a), luminance(b))
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)
}

/// Dark gray text is softer than black, but leaves backgrounds without a readable color.
@Suite struct SoftTheme {
    let textColors = [0x55, 0xFF]

    @Test func isReadableOnWhiteAndBlack() {
        #expect(contrast(0x55, 0xFF) >= 4.5)
        #expect(contrast(0xFF, 0x00) >= 4.5)
    }

    func everyBackgroundHasAReadableTextColor(seed: UInt64) throws {
        try check(forAll(in: 0...255) { background in
            exists(in: textColors) { text in
                contrast(text, background) >= 4.5
            }
        }, seed: seed)
    }
}

@Suite struct BlackAndWhiteTheme {
    let textColors = [0x00, 0xFF]

    @Test func everyBackgroundHasAReadableTextColor() throws {
        try check(forAll(in: 0...255) { background in
            exists(in: textColors) { text in
                contrast(text, background) >= 4.5
            }
        })
    }
}
