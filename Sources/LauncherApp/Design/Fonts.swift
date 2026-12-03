#if canImport(AppKit)
import AppKit
import CoreText
import LauncherKit

/// Inter Variable, the reference's own files (Resources/Fonts), set as
/// Chromium sets it: each character in its script's face, at a weight on
/// the `wght` axis. The files have no optical-size axis, so there is none
/// to set: Chromium can't apply one either.
final class InterFonts: @unchecked Sendable {
    let faces: FontFaces
    /// One descriptor per face, in inter.json's order; nil where a file
    /// wouldn't load.
    private let descriptors: [CTFontDescriptor?]

    /// The `wght` axis tag.
    static let weightAxis = NSNumber(value: 0x7767_6874)

    /// The app's own copy.
    static let shared: InterFonts? = Bundle.main.resourceURL.flatMap {
        try? InterFonts(folder: $0.appendingPathComponent("Fonts"))
    }

    init(folder: URL) throws {
        faces = try FontFaces(manifest: folder.appendingPathComponent("inter.json"))
        descriptors = faces.faces.map { face in
            let url = folder.appendingPathComponent(face.file) as CFURL
            let found = CTFontManagerCreateFontDescriptorsFromURL(url) as? [CTFontDescriptor]
            return found?.first
        }
    }

    /// Whether every face's file loaded.
    var isComplete: Bool { descriptors.allSatisfy { $0 != nil } }

    /// Face `index` at `size` points and a CSS weight; nil if its file
    /// didn't load.
    func font(face index: Int, size: CGFloat, weight: Int) -> CTFont? {
        guard let base = descriptors[index] else { return nil }
        let attributes = [kCTFontVariationAttribute: [Self.weightAxis: NSNumber(value: weight)]]
        let descriptor = CTFontDescriptorCreateCopyWithAttributes(base, attributes as CFDictionary)
        return CTFontCreateWithFontDescriptor(descriptor, size, nil)
    }

    /// The system font where no face covers a character, as the reference's
    /// next family (-apple-system) is.
    static func systemFont(size: CGFloat, weight: Int) -> CTFont {
        NSFont.systemFont(ofSize: size, weight: Self.systemWeight(weight)) as CTFont
    }

    static func systemWeight(_ css: Int) -> NSFont.Weight {
        switch css {
        case ..<150: .ultraLight
        case ..<250: .thin
        case ..<350: .light
        case ..<450: .regular
        case ..<550: .medium
        case ..<650: .semibold
        case ..<750: .bold
        case ..<850: .heavy
        default: .black
        }
    }

    /// The text with each run in its face, ready for CoreText (or SwiftUI
    /// through AttributedString).
    func attributed(_ text: String, size: CGFloat, weight: Int) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for run in faces.runs(in: text) {
            let font = run.face.flatMap { font(face: $0, size: size, weight: weight) }
                ?? Self.systemFont(size: size, weight: weight)
            result.append(NSAttributedString(string: String(text[run.range]), attributes: [.font: font]))
        }
        return result
    }

    /// How wide the text sets, in points, as one line.
    func width(_ text: String, size: CGFloat, weight: Int) -> CGFloat {
        let line = CTLineCreateWithAttributedString(attributed(text, size: size, weight: weight))
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }
}
#endif
