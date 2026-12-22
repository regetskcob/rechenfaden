// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import SwiftUI

/// Sizes of the sheet. With a pointer the column can be as fine as other Mac lists; fingers need more room.
nonisolated enum PaperSize {
    #if targetEnvironment(macCatalyst)
    static let column = 320.0, side = 12.0, above = 4.0, spacing = 0.0
    static let expression = Font.system(size: 12, design: .rounded), result = Font.system(size: 13, weight: .semibold, design: .rounded)
    static let name = Font.system(size: 10), heading = Font.system(size: 13, weight: .bold)
    static let token = 18.0, tokenPadding = 4.0
    static let line = 18.0, cursor = 14.0, tile = 90.0, tileHeight = 28.0, tileCorner = 9.0
    static let toggle = CGSize(width: 28, height: 20)
    static let title = 13.0
    #else
    static let column = 400.0, side = 16.0, above = 8.0, spacing = 4.0
    static let expression = Font.system(.body, design: .rounded), result = Font.system(.title3, design: .rounded, weight: .semibold)
    static let name = Font.footnote, heading = Font.title3.bold()
    static let token = 27.0, tokenPadding = 7.0
    static let line = 28.0, cursor = 22.0, tile = 130.0, tileHeight = 44.0, tileCorner = 16.0
    static let toggle = CGSize(width: 44, height: 36)
    static let title = 17.0
    #endif
}
