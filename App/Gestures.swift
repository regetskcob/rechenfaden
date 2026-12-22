// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import SwiftUI

enum DragPhase { case began, moved(CGSize), ended }

/// A UIKit pan, because it can step back in favour of scrolling, which `DragGesture` cannot.
struct Pan: UIGestureRecognizerRepresentable {
    var horizontalOnly = false
    var pencil = true
    let action: (DragPhase) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var horizontalOnly = false
        /// Only drags that start in here count.
        var region: CGRect?
        var converter: CoordinateSpaceConverter?
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            if recognizer.isCanvasZooming { return false }
            if let region, let converter {
                let tip = converter.localLocation, moved = converter.localTranslation ?? .zero
                return region.contains(CGPoint(x: tip.x - moved.x, y: tip.y - moved.y))
            }
            guard horizontalOnly, let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y)
        }
        // Scrolling and swipe actions wait until this pan has decided.
        func gestureRecognizer(_: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        if !pencil { pan.allowedTouchTypes = UITouch.TouchType.exceptPencil }
        context.coordinator.horizontalOnly = horizontalOnly
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let offset = recognizer.translation(in: recognizer.view?.window)
        switch recognizer.state {
        case .began: action(.began); action(.moved(CGSize(width: offset.x, height: offset.y)))
        case .changed: action(.moved(CGSize(width: offset.x, height: offset.y)))
        case .ended, .cancelled, .failed: action(.ended)
        default: break
        }
    }
}

extension UITouch.TouchType {
    static let exceptPencil = [direct, indirect, indirectPointer].map { NSNumber(value: $0.rawValue) }
}

/// Pulls a thread and reports where the tip is, not how far it went: a quick pan starts late and would fall short.
/// With `pencilOnly` a stroke may start anywhere on a card, while fingers keep moving cards and scrolling.
struct ThreadPull: UIGestureRecognizerRepresentable {
    var pencilOnly = false
    /// Where on the view a pull may start, everywhere if `nil`.
    var region: CGRect?
    /// The position of the tip inside the view, `nil` once the stroke is over.
    let action: (CGPoint?) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Pan.Coordinator {
        let coordinator = Pan.Coordinator()
        coordinator.converter = converter
        return coordinator
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        if pencilOnly { pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)] }
        context.coordinator.region = region
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_: UIPanGestureRecognizer, context: Context) { context.coordinator.region = region }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: action(context.converter.localLocation)
        case .ended, .cancelled, .failed: action(nil)
        default: break
        }
    }
}

/// Moving a card: hold briefly on a touch screen so that scrolling stays possible, drag at once with a pointer.
/// A drag that starts in `port` pulls a thread instead: on the Mac a card gets the touch even where its port lies above it.
struct CardDrag: UIGestureRecognizerRepresentable {
    var port = CGRect.null
    var pull: (CGPoint?) -> Void = { _ in }
    let action: (DragPhase) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var start = CGPoint.zero, isPulling = false
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool { !recognizer.isCanvasZooming }
    }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIGestureRecognizer {
        #if targetEnvironment(macCatalyst)
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
        #else
        let press = UILongPressGestureRecognizer()
        press.minimumPressDuration = 0.22
        press.allowedTouchTypes = UITouch.TouchType.exceptPencil
        press.delegate = context.coordinator
        return press
        #endif
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIGestureRecognizer, context: Context) {
        let point = recognizer.location(in: recognizer.view?.window)
        if recognizer.state == .began {
            // A pan begins a few points after the pointer went down.
            let tip = context.converter.localLocation, moved = context.converter.localTranslation ?? .zero
            context.coordinator.isPulling = port.contains(CGPoint(x: tip.x - moved.x, y: tip.y - moved.y))
        }
        if context.coordinator.isPulling {
            switch recognizer.state {
            case .began, .changed: pull(context.converter.localLocation)
            case .ended, .cancelled, .failed: pull(nil)
            default: break
            }
            return
        }
        switch recognizer.state {
        case .began: context.coordinator.start = point; action(.began)
        case .changed:
            let start = context.coordinator.start
            action(.moved(CGSize(width: point.x - start.x, height: point.y - start.y)))
        case .ended, .cancelled, .failed: action(.ended)
        default: break
        }
    }
}

/// Dragging to the right moves numbers and pulls threads here. Going back stays on the screen edge and the button,
/// otherwise the system takes every such drag as a swipe back to the list.
struct EdgeOnlyBackSwipe: UIViewControllerRepresentable {
    final class Controller: UIViewController {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            var next: UIViewController? = parent
            while let current = next {
                (current as? UINavigationController)?.interactiveContentPopGestureRecognizer?.isEnabled = false
                next = current.parent
            }
        }
    }

    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.view.isUserInteractionEnabled = false
        return controller
    }
    func updateUIViewController(_: Controller, context: Context) {}
}
