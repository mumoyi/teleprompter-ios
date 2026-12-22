import Observation
import SwiftUI
import UIKit

@MainActor @Observable
final class TeleprompterEngine {
    private(set) var isRunning = false
    var speed: Double = 35
    var resetID = 0
    @ObservationIgnored private var clock = ScrollClock()

    func resume() { clock.resume(); isRunning = true }
    func pause() { clock.pause(); isRunning = false }
    func toggle() { isRunning ? pause() : resume() }
    func reset() { clock.reset(); isRunning = false; resetID += 1 }
    func seek(_ value: Double, maximum: Double) { clock.seek(to: value, maximum: maximum); isRunning = false }
    func advance(_ timestamp: Double, maximum: Double) -> Double {
        let offset = clock.advance(timestamp: timestamp, speed: speed, maximum: maximum)
        if isRunning != clock.isRunning { isRunning = clock.isRunning }
        return offset
    }
}

struct TeleprompterText: UIViewRepresentable {
    let text: String
    let fontSize: Double
    let engine: TeleprompterEngine

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = false
        view.backgroundColor = .clear
        view.textColor = .white
        view.textContainerInset = UIEdgeInsets(top: 14, left: 14, bottom: 100, right: 14)
        view.showsVerticalScrollIndicator = false
        view.alwaysBounceVertical = false
        view.delegate = context.coordinator
        context.coordinator.textView = view
        context.coordinator.start()
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        if context.coordinator.text != text || context.coordinator.fontSize != fontSize {
            let offset = view.contentOffset
            let style = NSMutableParagraphStyle()
            style.lineSpacing = fontSize * 0.30
            view.attributedText = NSAttributedString(string: text, attributes: [
                .font: UIFont.systemFont(ofSize: fontSize, weight: .semibold),
                .foregroundColor: UIColor.white, .paragraphStyle: style,
            ])
            context.coordinator.text = text
            context.coordinator.fontSize = fontSize
            view.setContentOffset(CGPoint(x: 0, y: max(0, min(offset.y, view.contentSize.height - view.bounds.height))), animated: false)
            engine.seek(Double(view.contentOffset.y), maximum: context.coordinator.maximum)
        }
        if context.coordinator.resetID != engine.resetID {
            view.setContentOffset(.zero, animated: false)
            context.coordinator.resetID = engine.resetID
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(engine: engine) }
    static func dismantleUIView(_ uiView: UITextView, coordinator: Coordinator) { coordinator.stop() }

    @MainActor final class Coordinator: NSObject, UITextViewDelegate {
        weak var textView: UITextView?
        let engine: TeleprompterEngine
        var displayLink: CADisplayLink?
        var text = ""
        var fontSize: Double = 0
        var resetID = 0
        var maximum: Double { guard let view = textView else { return 0 }; return Double(max(0, view.contentSize.height - view.bounds.height)) }

        init(engine: TeleprompterEngine) { self.engine = engine }
        func start() {
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
        func stop() { displayLink?.invalidate(); displayLink = nil }
        @objc private func tick(_ link: CADisplayLink) {
            guard let view = textView, engine.isRunning, !view.isDragging, !view.isDecelerating else { return }
            let offset = engine.advance(link.timestamp, maximum: maximum)
            view.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
        }
        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { engine.pause() }
        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            if scrollView.isDragging || scrollView.isDecelerating {
                engine.seek(Double(scrollView.contentOffset.y), maximum: maximum)
            }
        }
    }
}
