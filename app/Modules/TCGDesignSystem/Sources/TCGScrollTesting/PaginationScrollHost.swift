import SwiftUI

#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

public struct PaginationScrollMetrics: Sendable {
    static let zero = Self(offset: 0, height: 0, maxOffset: 0)

    public let offset: CGFloat
    public let height: CGFloat
    public let maxOffset: CGFloat
}

#if os(macOS)
    @MainActor
    public struct PaginationScrollHost<Content: View> {
        private let window: NSWindow
        private let controller: NSHostingController<Content>

        public init(_ content: Content, viewport: CGRect) {
            controller = NSHostingController(rootView: content)
            window = NSWindow(
                contentRect: viewport,
                styleMask: [.titled],
                backing: .buffered,
                defer: false
            )
            window.contentViewController = controller
            window.makeKeyAndOrderFront(nil)
            window.layoutIfNeeded()
        }

        public func scrollToBottom() {
            scrollDown(by: .greatestFiniteMagnitude)
        }

        public func scrollDown(by distance: CGFloat) {
            guard let scroll = scrollView(in: controller.view), let document = scroll.documentView else { return }
            let clip = scroll.contentView
            let bounds = document.bounds
            let offset =
                document.isFlipped
                ? min(clip.bounds.minY + distance, bounds.maxY - clip.bounds.height)
                : max(clip.bounds.minY - distance, bounds.minY)
            clip.scroll(to: CGPoint(x: clip.bounds.minX, y: offset))
            scroll.reflectScrolledClipView(clip)
        }

        public var metrics: PaginationScrollMetrics {
            guard let scroll = scrollView(in: controller.view), let document = scroll.documentView else {
                return .zero
            }
            let visible = scroll.documentVisibleRect
            let bounds = document.bounds
            let offset = document.isFlipped ? visible.minY - bounds.minY : bounds.maxY - visible.maxY
            return PaginationScrollMetrics(
                offset: offset,
                height: bounds.height,
                maxOffset: bounds.height - visible.height
            )
        }

        public func close() { window.orderOut(nil) }

        private func scrollView(in view: NSView) -> NSScrollView? {
            view as? NSScrollView ?? view.subviews.lazy.compactMap(scrollView).first
        }
    }
#else
    @MainActor
    public struct PaginationScrollHost<Content: View> {
        private let window: UIWindow
        private let controller: UIHostingController<Content>

        public init(_ content: Content, viewport: CGRect) {
            controller = UIHostingController(rootView: content)
            window = UIWindow(frame: viewport)
            window.rootViewController = controller
            window.isHidden = false
            controller.beginAppearanceTransition(true, animated: false)
            controller.endAppearanceTransition()
            window.layoutIfNeeded()
        }

        public func scrollToBottom() {
            scrollDown(by: .greatestFiniteMagnitude)
        }

        public func scrollDown(by distance: CGFloat) {
            guard let scroll = scrollView(in: controller.view) else { return }
            let offset = min(scroll.contentOffset.y + distance, bottom(in: scroll))
            scroll.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
        }

        public var metrics: PaginationScrollMetrics {
            guard let scroll = scrollView(in: controller.view) else { return .zero }
            return PaginationScrollMetrics(
                offset: scroll.contentOffset.y,
                height: scroll.contentSize.height,
                maxOffset: bottom(in: scroll)
            )
        }

        private func bottom(in scroll: UIScrollView) -> CGFloat {
            scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height
        }

        public func close() { window.isHidden = true }

        private func scrollView(in view: UIView) -> UIScrollView? {
            view as? UIScrollView ?? view.subviews.lazy.compactMap(scrollView).first
        }
    }
#endif
