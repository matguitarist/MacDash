import SwiftUI

/// The spacing scale (from BenchLog's UI/Grid.swift). Every padding, spacing, and size sits on a 4 pt grid.
enum Space {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 24
    static let section: CGFloat = 32
    /// Window and page margins.
    static let margin: CGFloat = 20
}

/// Corner radii. Cards on a page use `card`, banners `banner`, small swatches `control`.
enum Radius {
    static let control: CGFloat = 8
    static let banner: CGFloat = 12
    static let card: CGFloat = 16
}
