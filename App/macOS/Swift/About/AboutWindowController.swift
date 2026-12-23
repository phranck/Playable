//
//  Created by Frank Gregor on 22.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

import AppKit
import SwiftUI

/**
 The window the About panel lives in.

 Escape closes it. AppKit sends `cancelOperation(_:)` down the responder chain for that key and nothing
 in the panel answers it, so the window is where it is taken.
 */
final class AboutWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) {
        close()
    }
}

/**
 Playable's own About panel, in place of the one `orderFrontStandardAboutPanel:` puts up.

 Reachable from the Objective-C side as `LWAboutWindowController`, which is how the About menu item
 opens it. That menu item is the only thing about the panel that crosses the boundary between the two
 halves of the app.

 There is one panel and it belongs to the app rather than to a window, which is what lets it be opened
 from the menu bar whilst nothing else is standing. `shared` is built as soon as the menu is, so it holds
 nothing until somebody asks for it: the window, the view and the clip behind them are made on the first
 open and kept afterwards, because building them again each time would start the clip from nothing.

 The window is fixed at the size the design asks for and carries no title bar of its own, so the clip
 runs to all four edges. It is put into the dark appearance whatever the rest of the app is in, because
 the content stands on a dimmed picture and the buttons have to sit on that same surface.
 */
@objc(LWAboutWindowController)
public final class AboutWindowController: NSWindowController {
    /// The one panel, and what the About menu item points at.
    @objc public static let shared = AboutWindowController()

    private lazy var backgroundPlayer = AboutBackgroundPlayer(clipURL: AboutContent.backgroundClipURL)

    /// Held here rather than read back from `window`, because reading that before anything has been set
    /// sends `NSWindowController` looking for a nib this panel does not have.
    private var panelWindow: AboutWindow?

    private init() {
        super.init(window: nil)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used: this window is built in code")
    }
}

// MARK: - API

extension AboutWindowController {
    /// Brings the panel up and starts the clip behind it.
    @objc public func showAboutWindow() {
        let window = panelWindow ?? makePanelWindow()
        panelWindow = window
        self.window = window

        backgroundPlayer.start()

        showWindow(self)
        window.makeKeyAndOrderFront(self)
        NSApp.activate()
    }
}

// MARK: - NSWindowDelegate

extension AboutWindowController: NSWindowDelegate {
    /// Stops the clip rather than leaving it running behind a window nobody can see.
    public func windowWillClose(_ notification: Notification) {
        backgroundPlayer.stop()
    }
}

// MARK: - Private

private extension AboutWindowController {
    func makePanelWindow() -> AboutWindow {
        let window = AboutWindow(contentRect: NSRect(origin: .zero, size: AboutMetrics.windowSize),
                                 styleMask: [.titled, .closable, .fullSizeContentView],
                                 backing: .buffered,
                                 defer: true)

        // No title bar. `fullSizeContentView` puts the clip under where one would be, and the title
        // itself is left set because VoiceOver and the Window menu still read it.
        window.title = AboutContent.windowTitle
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .darkAqua)

        // The close button on its own. macOS draws all three whenever a window is titled and disables
        // the ones the style mask leaves out, and two dead buttons beside a live one read as a title
        // bar that somebody forgot to finish.
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true

        // Dragging anywhere that is not a control moves the window, which is the only way to move it
        // now that there is no bar to take hold of.
        window.isMovableByWindowBackground = true

        // The panel is opened again and again out of the same controller, so it has to survive closing.
        window.isReleasedWhenClosed = false
        window.delegate = self

        window.contentView = NSHostingView(rootView: AboutScene(player: backgroundPlayer.player,
                                                                window: window))
        window.center()

        return window
    }
}
