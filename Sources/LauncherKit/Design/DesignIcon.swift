import Foundation

/// The command icons the owner's frame draws (design/launcher.svg): a white
/// glyph on one of the design's three solid tiles. Which command has which
/// is the core's to say; until it does, only the design frame's fixture
/// names them (see `RowLook.Picture.design`).
public enum DesignIcon: String, Sendable, CaseIterable {
    /// Three lines with dots, on red ("See what's new").
    case list
    /// Two links of a chain, on purple (the drafts).
    case link
    /// Two arrows out to the corners, on blue ("Maximize").
    case arrows

    /// The tile's colour.
    public var tile: TokenColor {
        switch self {
        case .list: Design.Color.iconRed
        case .link: Design.Color.iconPurple
        case .arrows: Design.Color.iconBlue
        }
    }

    /// The glyph's strokes, on the tile's own 22-unit grid, as the frame
    /// draws them (its paths moved to the tile's corner).
    public var strokes: [String] {
        switch self {
        case .list:
            ["M8.6663 7.5H15.6663M8.6663 11H15.6663M8.6663 14.5H15.6663M6.333 7.5H6.3388M6.333 11H6.3388M6.333 14.5H6.3388"]
        case .link:
            [
                "M9.833 11.583C10.0835 11.918 10.4031 12.195 10.7702 12.396C11.1372 12.596 11.5431 12.715 11.9602 12.745"
                    + "C12.3774 12.775 12.7961 12.715 13.188 12.569C13.5798 12.423 13.9357 12.194 14.2313 11.898L15.9813 10.148"
                    + "C16.5126 9.598 16.8066 8.861 16.8 8.096C16.7933 7.332 16.4866 6.6 15.9458 6.059"
                    + "C15.405 5.519 14.6735 5.212 13.9088 5.205C13.144 5.199 12.4073 5.493 11.8572 6.024L10.8538 7.021",
                "M12.1663 10.417C11.9158 10.082 11.5962 9.805 11.2291 9.604C10.8621 9.404 10.4562 9.284 10.0391 9.255"
                    + "C9.6219 9.225 9.2032 9.285 8.8113 9.431C8.4195 9.577 8.0636 9.806 7.768 10.102L6.018 11.852"
                    + "C5.4867 12.402 5.1927 13.139 5.1993 13.903C5.206 14.668 5.5127 15.4 6.0535 15.94"
                    + "C6.5943 16.481 7.3258 16.788 8.0905 16.795C8.8553 16.801 9.592 16.507 10.1421 15.976L11.1396 14.978",
            ]
        case .arrows:
            ["M16.25 9.25V5.75H12.75M16.25 5.75L12.1667 9.833M5.75 12.75V16.25H9.25M5.75 16.25L9.8333 12.167"]
        }
    }

    /// The grid the strokes are drawn on: the tile's own size.
    public static let grid: Double = 22
}
