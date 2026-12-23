// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import SwiftUI
import UniformTypeIdentifiers
import RechenfadenKit

/// A sheet as it looks outside of the app: black on white, with results at the right edge.
struct SharedPaper {
    let sheet: Sheet
    var group: UUID?
    var showsSteps = true

    enum Failure: LocalizedError { case drawing; var errorDescription: String? { "Die Seite ließ sich nicht zeichnen." } }

    /// A4 in points.
    static let page = CGSize(width: 595, height: 842)
    private static let margin = 48.0, footer = 30.0
    private var width: Double { Self.page.width - 2 * Self.margin }

    private struct Block { let view: AnyView, height: Double, isHeading: Bool, group: UUID? }

    private func block(_ view: some View, isHeading: Bool = false, group: UUID? = nil) -> Block {
        let sized = AnyView(view.frame(width: width, alignment: .leading).fixedSize(horizontal: false, vertical: true))
        var height = 0.0
        ImageRenderer(content: sized).render { size, _ in height = size.height }
        return Block(view: sized, height: height, isHeading: isHeading, group: group)
    }

    private func heading(_ name: String, group: UUID? = nil) -> Block {
        block(Text(name).font(.system(size: 15, weight: .bold, design: .rounded)).padding(.top, 16).padding(.bottom, 5), isHeading: true, group: group)
    }

    private var title: Block {
        block(VStack(alignment: .leading, spacing: 4) {
            Text(sheet.title).font(.system(size: 24, weight: .bold, design: .rounded))
            Text(Date.now.formatted(.dateTime.day().month(.wide).year().locale(NumberText.locale))).font(.system(size: 11)).foregroundStyle(.gray)
        }.padding(.bottom, 14))
    }

    private func rows(_ evaluator: Evaluator) -> [Block] {
        var groups: [UUID: UUID] = [:]
        for line in sheet.lines where line.isHeading { for member in sheet.group(of: line.id) { groups[member.id] = line.id } }
        let lines = sheet.excerpt(group), unitWidth = Self.unitWidth(lines.map { evaluator.columns($0.id).unit })
        return lines.map { line in
            line.isHeading ? heading(line.name, group: line.id)
                : block(PaperRow(line: line, sheet: sheet, evaluator: evaluator, showsSteps: showsSteps, unitWidth: unitWidth), group: groups[line.id])
        }
    }

    /// Room for the longest unit. An unusually long one gets smaller instead of pushing all numbers aside.
    private static func unitWidth(_ units: [String]) -> Double {
        let font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        return min(60, units.map { ($0 as NSString).size(withAttributes: [.font: font]).width.rounded(.up) + 1 }.max() ?? 0)
    }

    /// The front page of a long calculation: what every group comes to, and the total.
    private func overview(_ evaluator: Evaluator) -> [Block]? {
        let groups = sheet.overview(evaluator)
        guard group == nil, groups.count > 1 else { return nil }
        // Without a pinned total, the last amount is only worth a line of its own if no group has it already.
        let unitWidth = Self.unitWidth(["€"] + groups.flatMap { $0.results.map { evaluator.columns($0.id).unit } })
        let listed = Set(groups.flatMap { $0.results.map(\.id) })
        let total = sheet.total(evaluator).flatMap { $0.id == sheet.pinned || !listed.contains($0.id) ? $0 : nil }.map { line in
            block(ResultRow(name: sheet.name(of: line.id), value: evaluator.columns(line.id), error: evaluator.result(line.id).error, unitWidth: unitWidth, isTotal: true).padding(.top, 10))
        }
        return [heading("Übersicht")] + groups.map { entry in
            block(OverviewRow(name: entry.heading.name, results: entry.results.map { (sheet.name(of: $0.id), evaluator.columns($0.id), evaluator.result($0.id).error) }, unitWidth: unitWidth))
        } + (total.map { [$0] } ?? [])
    }

    // MARK: Output

    func pdf() throws -> (data: Data, pages: [UIImage]) {
        let evaluator = Evaluator(sheet), rows = rows(evaluator)
        var pages = paginate([title] + rows)
        if pages.count > 1, let overview = overview(evaluator) { pages = paginate([title] + overview) + paginate(rows) }
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: Self.page)
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, [kCGPDFContextTitle: sheet.title] as CFDictionary) else { throw Failure.drawing }
        var pictures: [UIImage] = []
        for (index, blocks) in pages.enumerated() {
            let view = VStack(alignment: .leading, spacing: 0) {
                stack(blocks)
                Spacer(minLength: 0)
                HStack { Text(pages.count > 1 ? "\(sheet.title) · Rechenfaden" : "Rechenfaden").lineLimit(1); Spacer(); if pages.count > 1 { Text("Seite \(index + 1) von \(pages.count)") } }
                    .font(.system(size: 9)).foregroundStyle(.gray)
            }
            .padding(Self.margin)
            .frame(width: Self.page.width, height: Self.page.height)
            .modifier(Printed())
            let renderer = ImageRenderer(content: view)
            context.beginPDFPage(nil)
            renderer.render { _, draw in draw(context) }
            context.endPDFPage()
            renderer.scale = 2
            guard let picture = renderer.uiImage else { throw Failure.drawing }
            pictures.append(picture)
        }
        context.closePDF()
        return (data as Data, pictures)
    }

    /// One A4 page, or a longer strip when that is not enough.
    func image() throws -> (png: Data, picture: UIImage) {
        let blocks = [title] + rows(Evaluator(sheet)), height = max(Self.page.height, blocks.map(\.height).reduce(0, +) + 2 * Self.margin)
        let renderer = ImageRenderer(content: stack(blocks).padding(Self.margin).frame(minHeight: Self.page.height, alignment: .top).modifier(Printed()))
        // Very tall pictures would exceed what the system can draw.
        renderer.scale = min(3, 8000 / height)
        guard let picture = renderer.uiImage, let png = picture.pngData() else { throw Failure.drawing }
        return (png, picture)
    }

    private func stack(_ blocks: [Block]) -> some View {
        VStack(alignment: .leading, spacing: 0) { ForEach(blocks.indices, id: \.self) { blocks[$0].view } }
    }

    /// Fills page after page. A group moves to the next page as a whole if it fits there.
    /// Otherwise it goes on below a repeated heading, and a heading never stands alone at the bottom.
    private func paginate(_ blocks: [Block]) -> [[Block]] {
        let room = Self.page.height - 2 * Self.margin - Self.footer
        var pages: [[Block]] = [[]], used = 0.0
        for (index, block) in blocks.enumerated() {
            var needed = block.height
            if block.isHeading {
                let whole = blocks[(index + 1)...].prefix { !$0.isHeading && $0.group == block.group }.map(\.height).reduce(needed, +)
                // Right below the title it stays, or the title would have a page to itself.
                needed = whole <= room && index != 1 ? whole : needed + (index + 1 < blocks.count ? blocks[index + 1].height : 0)
            }
            if used + needed > room, !pages[pages.count - 1].isEmpty {
                pages.append([]); used = 0
                if !block.isHeading, let group = block.group, let name = sheet.line(group)?.name {
                    let again = heading(name + " (Fortsetzung)", group: group)
                    pages[pages.count - 1].append(again); used = again.height
                }
            }
            pages[pages.count - 1].append(block)
            used += block.height
        }
        return pages
    }

    /// The name of the file is what the receiver sees.
    static func write(_ data: Data, title: String, as type: UTType) throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: "Teilen", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = title.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: "-").trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let file = folder.appending(path: name.isEmpty ? "Rechnung" : String(name.prefix(80))).appendingPathExtension(for: type)
        try data.write(to: file, options: .atomic)
        return file
    }
}

private struct Printed: ViewModifier {
    func body(content: Content) -> some View {
        content.foregroundStyle(.black).background(.white).environment(\.colorScheme, .light).environment(\.dynamicTypeSize, .large)
    }
}

private struct PaperRow: View {
    let line: Line, sheet: Sheet, evaluator: Evaluator, showsSteps: Bool, unitWidth: Double

    var body: some View {
        ResultRow(
            name: sheet.name(of: line.id), detail: showsSteps && !evaluator.repeatsInput(line, in: sheet) ? sheet.expressionText(line.atoms) : nil,
            value: evaluator.columns(line.id), error: evaluator.result(line.id).error, unitWidth: unitWidth, isTotal: line.id == sheet.pinned)
    }
}

/// Numbers end at one edge and units begin at the next. All have the same size, also the total, or their digits would not line up.
private struct ResultRow: View {
    let name: String
    var detail: String?
    let value: (number: String, unit: String)
    var error: String?
    let unitWidth: Double
    var isTotal = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 12, weight: isTotal ? .bold : .medium))
                if let detail { Text(detail).font(.system(size: 10)).foregroundStyle(.gray) }
            }
            Spacer(minLength: 0)
            Group {
                if let error { Text(error).foregroundStyle(.red).multilineTextAlignment(.trailing) } else {
                    HStack(alignment: .firstTextBaseline, spacing: unitWidth > 0 ? 4 : 0) {
                        Text(value.number).monospacedDigit()
                        Text(value.unit).lineLimit(1).minimumScaleFactor(0.5).frame(width: unitWidth, alignment: .leading)
                    }
                    .fixedSize()
                }
            }
            .font(.system(size: 12, weight: .semibold, design: .rounded))
        }
        .padding(.vertical, isTotal ? 8 : 5)
        .overlay(alignment: .top) { if isTotal { Rectangle().fill(.black).frame(height: 1) } }
        .overlay(alignment: .bottom) {
            // A double rule closes a calculation.
            if isTotal { VStack(spacing: 1.5) { Rectangle().frame(height: 0.75); Rectangle().frame(height: 0.75) } } else { Rectangle().fill(Color(white: 0.88)).frame(height: 0.5) }
        }
    }
}

/// A group on the front page. A single result stands next to its name, several are listed below.
private struct OverviewRow: View {
    let name: String, results: [(name: String, value: (number: String, unit: String), error: String?)], unitWidth: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if results.count == 1 { ResultRow(name: name, detail: results[0].name, value: results[0].value, error: results[0].error, unitWidth: unitWidth) } else {
                Text(name).font(.system(size: 12, weight: .medium)).padding(.top, 5)
                ForEach(results.indices, id: \.self) { ResultRow(name: results[$0].name, value: results[$0].value, error: results[$0].error, unitWidth: unitWidth).padding(.leading, 14) }
            }
        }
    }
}
