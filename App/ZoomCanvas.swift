// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import SwiftUI
import RechenfadenKit

/// How the canvas is shown. Shared between the buttons, the menu commands and the scroll view.
@Observable
final class CanvasZoom {
    /// Follows the scroll view at the end of each zoom, not on every frame.
    fileprivate(set) var scale = 1.0
    /// Shows the whole chain and keeps doing so while it grows, until the user zooms.
    private(set) var fits = UserDefaults.standard.bool(forKey: "canvasFits") { didSet { UserDefaults.standard.set(fits, forKey: "canvasFits") } }
    /// The arrangement found for the whole chain. It stays while zooming, so the cards do not jump around under the fingers.
    var grid: CanvasLayout.Grid?
    /// Measured heights of the cards.
    var heights: CanvasLayout.Heights = [:]
    /// While a card moves, nothing else does.
    var isDragging = false
    @ObservationIgnored fileprivate weak var controller: ZoomController?

    func showAll() { fits = true }

    func showOriginal() {
        release()
        grid = nil
        controller?.zoom(to: 1)
    }

    func step(_ factor: Double) {
        release()
        controller?.zoom(to: scale * factor)
    }

    /// The user takes over from "show all".
    fileprivate func release() {
        guard fits else { return }
        grid = controller?.grid
        fits = false
    }

    func reveal(_ card: CGRect) { controller?.reveal(card) }
}

/// A UIKit scroll view, because it zooms around the fingers, bounces at the limits and takes a trackpad.
/// SwiftUI's own scroll view cannot zoom.
struct ZoomCanvas<Content: View>: UIViewControllerRepresentable {
    let zoom: CanvasZoom
    /// Size of the content at its original scale.
    let size: CGSize
    /// What bars and buttons cover.
    let insets: EdgeInsets
    /// No blurred bar at the top.
    let hidesBar: Bool
    let grid: CanvasLayout.Grid
    /// The scale that shows everything.
    let fitting: Double
    let cards: [CGRect]
    let content: Content

    func makeUIViewController(context: Context) -> ZoomController {
        let controller = ZoomController(zoom: zoom, content: AnyView(content))
        zoom.controller = controller
        return controller
    }

    func updateUIViewController(_ controller: ZoomController, context: Context) {
        withTransaction(context.transaction) { controller.host.rootView = AnyView(content) }
        controller.grid = grid
        controller.hidesBar = hidesBar
        controller.cards = cards
        controller.show(size: size, insets: UIEdgeInsets(top: insets.top, left: insets.leading, bottom: insets.bottom, right: insets.trailing), fitting: zoom.fits && !zoom.isDragging ? fitting : nil, smallest: fitting)
    }
}

final class ZoomController: UIViewController, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    static let largest = 2.5

    let host: UIHostingController<AnyView>
    fileprivate var grid = CanvasLayout.Grid(columns: 2)
    fileprivate var hidesBar = false { didSet { if hidesBar != oldValue { scroll.topEdgeEffect.isHidden = hidesBar } } }
    fileprivate var cards: [CGRect] = []
    private let zoom: CanvasZoom
    private let scroll = UIScrollView(), sheet = UIView(), dots = DotsView()
    private var size = CGSize.zero, covered = UIEdgeInsets.zero, fitting: Double?, smallest = 1.0
    private var laidOut = CGSize.zero
    private var wheelStart = 1.0

    init(zoom: CanvasZoom, content: AnyView) {
        self.zoom = zoom
        host = UIHostingController(rootView: content)
        super.init(nibName: nil, bundle: nil)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        scroll.delegate = self
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.maximumZoomScale = Self.largest
        scroll.alwaysBounceVertical = true
        scroll.backgroundColor = .clear
        scroll.frame = view.bounds
        scroll.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(scroll)
        scroll.addSubview(sheet)
        sheet.addSubview(dots)
        addChild(host)
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        sheet.addSubview(host.view)
        host.didMove(toParent: self)

        let tap = UITapGestureRecognizer(target: self, action: #selector(doubleTap(_:)))
        tap.numberOfTapsRequired = 2
        tap.cancelsTouchesInView = false
        tap.delegate = self
        scroll.addGestureRecognizer(tap)
        // Command and the wheel zoom with a mouse.
        let wheel = WheelPan(target: self, action: #selector(wheel(_:)))
        wheel.allowedScrollTypesMask = .all
        wheel.allowedTouchTypes = []
        wheel.delegate = self
        scroll.addGestureRecognizer(wheel)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard laidOut != view.bounds.size else { return }
        let first = laidOut == .zero
        laidOut = view.bounds.size
        arrange(animated: false)
        if first { scroll.contentOffset = CGPoint(x: middleOffset, y: -scroll.contentInset.top) }
    }

    fileprivate func show(size: CGSize, insets: UIEdgeInsets, fitting: Double?, smallest: Double) {
        guard size != self.size || insets != covered || fitting != self.fitting || smallest != self.smallest else { return }
        let grown = size.width - self.size.width
        (self.size, covered, self.fitting, self.smallest) = (size, insets, fitting, smallest)
        guard laidOut != .zero, !scroll.isZooming else { return }
        arrange(animated: !zoom.isDragging && fitting != nil)
        // Cards are placed around the middle, so they stay where they are when the content gets wider.
        if fitting == nil, scroll.contentInset.left <= covered.left { scroll.contentOffset.x += grown / 2 * scroll.zoomScale }
    }

    private func arrange(animated: Bool) {
        let work = { [self] in
            scroll.minimumZoomScale = min(0.5, smallest * 0.8)
            let scale = scroll.zoomScale
            sheet.bounds = CGRect(origin: .zero, size: size)
            sheet.center = CGPoint(x: size.width * scale / 2, y: size.height * scale / 2)
            scroll.contentSize = CGSize(width: size.width * scale, height: size.height * scale)
            host.view.frame = sheet.bounds
            dots.frame = sheet.bounds.insetBy(dx: -DotsView.reach, dy: -DotsView.reach)
            if let fitting {
                scroll.setZoomScale(fitting, animated: false)
                centre()
                scroll.contentOffset = CGPoint(x: middleOffset, y: -scroll.contentInset.top)
            } else { centre() }
        }
        if animated { UIView.animate(withDuration: 0.35, delay: 0, options: [.curveEaseInOut, .allowUserInteraction], animations: work) } else { work() }
        if fitting != nil { settle() }
    }

    private var middleOffset: CGFloat { (scroll.contentSize.width - scroll.bounds.width + covered.left - covered.right) / 2 - covered.left + covered.right }

    /// Content smaller than the screen sits in the middle of what is free.
    private func centre() {
        let free = scroll.bounds.inset(by: covered).size, content = scroll.contentSize
        let x = max(0, (free.width - content.width) / 2), y = max(0, (free.height - content.height) / 2)
        let insets = UIEdgeInsets(top: covered.top + y, left: covered.left + x, bottom: covered.bottom + y, right: covered.right + x)
        if scroll.contentInset != insets {
            scroll.contentInset = insets
            scroll.verticalScrollIndicatorInsets = covered
            scroll.horizontalScrollIndicatorInsets = covered
        }
    }

    /// After zooming in, the cards are drawn again at the new size instead of being stretched.
    private func settle() {
        let scale = scroll.zoomScale, base = view.traitCollection.displayScale
        host.traitOverrides.displayScale = min(max(4, base), base * max(1, scale))
        // Outside of a view update.
        Task { if abs(zoom.scale - scale) > 0.001 { zoom.scale = scale } }
    }

    // MARK: Zooming

    /// Keeps the point in the middle of the screen, or `point`, where it is.
    fileprivate func zoom(to scale: Double, around point: CGPoint? = nil) {
        fitting = nil
        let scale = min(max(scale, scroll.minimumZoomScale), scroll.maximumZoomScale)
        let free = scroll.bounds.inset(by: covered)
        let anchor = point ?? CGPoint(x: free.midX, y: free.midY)
        let place = sheet.convert(anchor, from: scroll), onScreen = CGPoint(x: anchor.x - scroll.bounds.minX, y: anchor.y - scroll.bounds.minY)
        UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) { [self] in
            scroll.setZoomScale(scale, animated: false)
            centre()
            scroll.contentOffset = limited(CGPoint(x: place.x * scale - onScreen.x, y: place.y * scale - onScreen.y))
        }
        settle()
    }

    private func limited(_ offset: CGPoint) -> CGPoint {
        let inset = scroll.contentInset, content = scroll.contentSize, bounds = scroll.bounds.size
        return CGPoint(
            x: min(max(offset.x, -inset.left), max(-inset.left, content.width + inset.right - bounds.width)),
            y: min(max(offset.y, -inset.top), max(-inset.top, content.height + inset.bottom - bounds.height))
        )
    }

    fileprivate func reveal(_ card: CGRect) {
        guard laidOut != .zero, !scroll.isZooming else { return }
        let scale = scroll.zoomScale, free = scroll.bounds.inset(by: covered)
        let frame = card.insetBy(dx: -12, dy: -12).applying(CGAffineTransform(scaleX: scale, y: scale))
        var offset = scroll.contentOffset
        if frame.minX < free.minX { offset.x += frame.minX - free.minX } else if frame.maxX > free.maxX { offset.x += min(frame.maxX - free.maxX, frame.minX - free.minX) }
        if frame.minY < free.minY { offset.y += frame.minY - free.minY } else if frame.maxY > free.maxY { offset.y += min(frame.maxY - free.maxY, frame.minY - free.minY) }
        offset = limited(offset)
        if offset != scroll.contentOffset { scroll.setContentOffset(offset, animated: true) }
    }

    func viewForZooming(in _: UIScrollView) -> UIView? { sheet }
    func scrollViewWillBeginZooming(_: UIScrollView, with _: UIView?) { fitting = nil; zoom.release() }
    func scrollViewDidZoom(_: UIScrollView) { centre() }
    func scrollViewDidEndZooming(_: UIScrollView, with _: UIView?, atScale _: CGFloat) {
        settle()
        // Changes that came in during the zoom.
        arrange(animated: false)
    }

    @objc private func doubleTap(_ tap: UITapGestureRecognizer) {
        if abs(scroll.zoomScale - 1) < 0.05 { zoom.showAll() } else {
            zoom.release()
            zoom(to: 1, around: tap.location(in: scroll))
        }
    }

    @objc private func wheel(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began: zoom.release(); fitting = nil; wheelStart = scroll.zoomScale
        case .changed:
            let scale = min(max(wheelStart * exp(pan.translation(in: view).y / 300), scroll.minimumZoomScale), scroll.maximumZoomScale)
            let anchor = pan.location(in: scroll), place = sheet.convert(anchor, from: scroll)
            let onScreen = CGPoint(x: anchor.x - scroll.bounds.minX, y: anchor.y - scroll.bounds.minY)
            scroll.setZoomScale(scale, animated: false)
            scroll.contentOffset = limited(CGPoint(x: place.x * scale - onScreen.x, y: place.y * scale - onScreen.y))
        case .ended, .cancelled: settle()
        default: break
        }
    }

    // Two quick taps on a card belong to the card.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard recognizer is UITapGestureRecognizer else { return true }
        let point = touch.location(in: sheet)
        return !cards.contains { $0.insetBy(dx: -8, dy: -8).contains(point) }
    }
    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        recognizer is WheelPan ? recognizer.modifierFlags.contains(.command) : true
    }
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        recognizer is WheelPan && other === scroll.panGestureRecognizer
    }
}

private final class WheelPan: UIPanGestureRecognizer {}

/// The dot grid reaches far beyond the cards. As a tiled pattern it costs no memory for its size.
private final class DotsView: UIView {
    static let reach = 2400.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = UIColor { traits in
            let tile = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24), format: UIGraphicsImageRendererFormat(for: traits)).image { context in
                UIColor.secondaryLabel.resolvedColor(with: traits).withAlphaComponent(0.3).setFill()
                context.cgContext.fillEllipse(in: CGRect(x: 11, y: 11, width: 2, height: 2))
            }
            return UIColor(patternImage: tile)
        }
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }
}

extension UIGestureRecognizer {
    /// Two fingers zoom or scroll the canvas; a card or number under one of them stays out of it.
    var isCanvasZooming: Bool {
        var next = view
        while let current = next {
            if let scroll = current as? UIScrollView, let pinch = scroll.pinchGestureRecognizer { return scroll.isZooming || pinch.numberOfTouches > 1 }
            next = current.superview
        }
        return false
    }
}
