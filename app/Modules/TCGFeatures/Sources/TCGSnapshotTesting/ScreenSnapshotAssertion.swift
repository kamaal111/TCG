//
//  ScreenSnapshotAssertion.swift
//  TCGFeatures
//

import SnapshotTesting
import SwiftUI
import TCGUtils
import Testing

/// Waits for exclusive screen capture, then compares light and dark images with their recorded baselines.
///
/// Captures from other suites wait until both appearance assertions finish.
///
/// ```swift
/// await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column) {
///     Text("Example screen")
/// }
/// ```
@MainActor
public func assertScreenSnapshot<Screen: View>(
    testName: String,
    fileID: StaticString,
    file filePath: StaticString,
    line: UInt,
    column: UInt,
    @ViewBuilder screen: () -> Screen
) async {
    await assertScreenSnapshot(
        testName: testName,
        fileID: fileID,
        file: filePath,
        line: line,
        column: column,
        includesPresentation: false,
        screen: screen
    )
}

#if os(iOS)
    /// Captures a mounted presentation and records an issue if the sheet never appears.
    @MainActor
    public func assertPresentedScreenSnapshot<Screen: View>(
        testName: String,
        fileID: StaticString,
        file filePath: StaticString,
        line: UInt,
        column: UInt,
        @ViewBuilder screen: () -> Screen
    ) async {
        await assertScreenSnapshot(
            testName: testName,
            fileID: fileID,
            file: filePath,
            line: line,
            column: column,
            includesPresentation: true,
            screen: screen
        )
    }
#endif

@MainActor
private func assertScreenSnapshot<Screen: View>(
    testName: String,
    fileID: StaticString,
    file filePath: StaticString,
    line: UInt,
    column: UInt,
    includesPresentation: Bool,
    @ViewBuilder screen: () -> Screen
) async {
    await ScreenTestQueue.acquire()
    defer { ScreenTestQueue.release() }

    #if os(iOS)
        let animationsWereEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(animationsWereEnabled) }
    #endif

    for scheme in [ColorScheme.light, .dark] {
        #if os(macOS)
            assertSnapshot(
                of: makeMacOSScreen(screen: screen(), scheme: scheme),
                // Small AppKit rendering differences across macOS releases affect controls and artwork.
                as: .image(precision: 0.999),
                named: "\(scheme)",
                fileID: fileID,
                file: filePath,
                testName: testName,
                line: line,
                column: column
            )
        #elseif os(iOS)
            let capture = MountedScreenSnapshot(
                screen: screen()
                    .environment(\.locale, TCGLocales.snapshot)
                    .transaction {
                        $0.animation = nil
                        $0.disablesAnimations = true
                    },
                scheme: scheme,
                includesPresentation: includesPresentation
            )
            let image = await capture.image()
            guard let image else {
                Issue.record(
                    includesPresentation
                        ? "The mounted sheet did not appear and settle within twelve seconds."
                        : "The mounted screen did not settle within twelve seconds.",
                    sourceLocation: SourceLocation(
                        fileID: "\(fileID)",
                        filePath: "\(filePath)",
                        line: Int(line),
                        column: Int(column)
                    )
                )
                return
            }
            assertSnapshot(
                of: image,
                as: .image,
                named: "iPhone-\(scheme)",
                fileID: fileID,
                file: filePath,
                testName: testName,
                line: line,
                column: column
            )
        #endif
    }
}

struct ScreenSnapshotSettling {
    private var previousFrame: Data?
    private var matchingFrames = 0
    private var lastChange: TimeInterval = 0

    mutating func observe(frame: Data, at timestamp: TimeInterval, hasActiveAnimations: Bool) -> Bool {
        if hasActiveAnimations || frame != previousFrame {
            matchingFrames = 0
            lastChange = timestamp
        } else {
            matchingFrames += 1
        }
        previousFrame = frame
        return matchingFrames >= 2 && timestamp - lastChange >= 0.5
    }

    #if os(iOS)
        static func hasActiveAnimations(in layer: CALayer) -> Bool {
            guard layer.speed != 0 else { return false }
            for key in layer.animationKeys() ?? [] {
                guard let animation = layer.animation(forKey: key) else { continue }
                // Liquid Glass uses infinite animations to track control geometry.
                // Those remain attached to a visually stationary hierarchy.
                guard animation.duration.isFinite else { continue }
                guard animation.duration > 0 else { continue }
                guard animation.repeatCount.isFinite else { continue }
                guard animation.repeatDuration.isFinite else { continue }
                return true
            }
            return (layer.sublayers ?? []).contains { hasActiveAnimations(in: $0) }
        }
    #endif
}

// Swift Testing runs suites concurrently. Keep mounted screen tests exclusive within a test process.
@MainActor
enum ScreenTestQueue {
    private static var isHostingScreen = false
    private static var waiting: [CheckedContinuation<Void, Never>] = []

    static func acquire() async {
        if !isHostingScreen {
            isHostingScreen = true
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    static func release() {
        guard !waiting.isEmpty else {
            isHostingScreen = false
            return
        }
        waiting.removeFirst().resume()
    }
}

#if os(iOS)
    @MainActor
    private final class MountedScreenSnapshot: NSObject {
        private let window: ScreenSnapshotWindow
        private let controller: UIViewController
        private let hosting: UIViewController
        private let traits: UITraitCollection
        private let includesPresentation: Bool
        private var settling = ScreenSnapshotSettling()
        private var completion: CheckedContinuation<UIImage?, Never>?
        private var deadline: CFTimeInterval?

        init<Screen: View>(screen: Screen, scheme: ColorScheme, includesPresentation: Bool) {
            let config = ViewImageConfig.iPhone13
            self.includesPresentation = includesPresentation
            traits = config.traits.modifyingTraits {
                $0.userInterfaceStyle = scheme == .dark ? .dark : .light
                $0.activeAppearance = .active
            }
            window = ScreenSnapshotWindow(config: config)
            hosting = UIHostingController(rootView: screen)
            controller = UIViewController()
            super.init()

            // UIKit controls resolve appearance through their window.
            window.traitOverrides.userInterfaceStyle = traits.userInterfaceStyle
            window.traitOverrides.activeAppearance = traits.activeAppearance
            if !includesPresentation {
                // Standalone toolbar symbols use the synthetic device's text size.
                window.traitOverrides.preferredContentSizeCategory = traits.preferredContentSizeCategory
            }
            controller.view.backgroundColor = .clear
            controller.view.frame = window.bounds
            hosting.view.frame = window.bounds
            hosting.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            controller.addChild(hosting)
            controller.view.addSubview(hosting.view)
            hosting.traitOverrides.userInterfaceStyle = traits.userInterfaceStyle
            hosting.traitOverrides.activeAppearance = traits.activeAppearance
            hosting.traitOverrides.horizontalSizeClass = traits.horizontalSizeClass
            hosting.traitOverrides.verticalSizeClass = traits.verticalSizeClass
            hosting.traitOverrides.userInterfaceIdiom = traits.userInterfaceIdiom
            hosting.traitOverrides.preferredContentSizeCategory = traits.preferredContentSizeCategory
            hosting.traitOverrides.layoutDirection = traits.layoutDirection
            hosting.traitOverrides.forceTouchCapability = traits.forceTouchCapability
            hosting.didMove(toParent: controller)
            window.rootViewController = controller
            window.isHidden = false
            controller.beginAppearanceTransition(true, animated: false)
            controller.endAppearanceTransition()
            controller.view.setNeedsLayout()
            controller.view.layoutIfNeeded()
            hosting.view.setNeedsLayout()
            hosting.view.layoutIfNeeded()
            // UIKit activity indicators keep animating even when UIView animations
            // are disabled. Capture a fixed layer time while retaining pixel settling.
            hosting.view.layer.speed = 0
            hosting.view.layer.timeOffset = 0
        }

        func image() async -> UIImage? {
            return await withCheckedContinuation { completion in
                self.completion = completion
                let displayLink = CADisplayLink(target: self, selector: #selector(captureFrame))
                displayLink.add(to: .main, forMode: .common)
            }
        }

        // Observe one mounted hierarchy instead of restarting SwiftUI and UIKit
        // initialization on each frame. The reference never participates in settling.
        @objc private func captureFrame(_ displayLink: CADisplayLink) {
            // Simulator startup can delay the first display callback.
            let timestamp = CACurrentMediaTime()
            if deadline == nil { deadline = timestamp + 12 }
            guard let deadline, timestamp < deadline else {
                finish(displayLink, image: nil)
                return
            }
            if includesPresentation {
                let presented = controller.presentedViewController ?? hosting.presentedViewController
                guard presented?.viewIfLoaded?.window === window else { return }
            }
            let view: UIView = includesPresentation ? window : hosting.view
            view.layoutIfNeeded()
            let renderer = UIGraphicsImageRenderer(bounds: view.bounds, format: .init(for: traits))
            let image = renderer.image { view.layer.render(in: $0.cgContext) }
            guard let data = image.pngData() else {
                finish(displayLink, image: nil)
                return
            }
            // layer.render captures model values, which can remain unchanged during
            // an animation. Its pixels alone cannot prove the hierarchy has settled.
            guard
                settling.observe(
                    frame: data,
                    at: timestamp,
                    hasActiveAnimations: ScreenSnapshotSettling.hasActiveAnimations(in: view.layer)
                )
            else { return }
            finish(displayLink, image: image)
        }

        private func finish(_ displayLink: CADisplayLink, image: UIImage?) {
            displayLink.invalidate()
            controller.beginAppearanceTransition(false, animated: false)
            controller.endAppearanceTransition()
            window.isHidden = true
            window.rootViewController = nil
            guard let completion else { preconditionFailure("A screen capture must have a waiting assertion.") }
            self.completion = nil
            completion.resume(returning: image)
        }
    }

    private final class ScreenSnapshotWindow: UIWindow {
        private let config: ViewImageConfig

        init(config: ViewImageConfig) {
            self.config = config
            guard let size = config.size else { preconditionFailure("Screen snapshots require a fixed device size.") }
            super.init(frame: CGRect(origin: .zero, size: size))
        }

        required init?(coder: NSCoder) {
            fatalError("Screen snapshot windows require a device configuration.")
        }

        override var safeAreaInsets: UIEdgeInsets { config.safeArea }
    }
#endif

#if os(macOS)
    // Keep bitmap dimensions independent of the host display scale.
    private final class SnapshotHostingView<Content: View>: NSHostingView<Content> {
        override func bitmapImageRepForCachingDisplay(in rect: NSRect) -> NSBitmapImageRep? {
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: Int(rect.width * 2),
                pixelsHigh: Int(rect.height * 2),
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            )
            bitmap?.size = rect.size
            return bitmap
        }
    }

    @MainActor
    private func makeMacOSScreen<Screen: View>(screen: Screen, scheme: ColorScheme) -> SnapshotHostingView<some View> {
        let hostingView = SnapshotHostingView(
            rootView:
                screen
                .frame(width: 1_280, height: 960, alignment: .topLeading)
                .preferredColorScheme(scheme)
                .environment(\.locale, TCGLocales.snapshot)
                .tint(.blue)
        )
        hostingView.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        hostingView.frame = NSRect(x: 0, y: 0, width: 1_280, height: 960)
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = (scheme == .dark ? NSColor.black : NSColor.white).cgColor

        return hostingView
    }
#endif
