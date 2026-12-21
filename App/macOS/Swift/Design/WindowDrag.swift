//
//  Created by Frank Gregor on 23.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

import AppKit
import SwiftUI

extension View {
    /**
     Lets a drag anywhere on this view pick the given window up.

     `NSWindow.isMovableByWindowBackground` is the ordinary way to do this and it does not reach here.
     It asks the view under the pointer whether it gives the mouse up, and inside a scroll view the
     answer is no whatever sits behind the content, so a panel made of scrolling columns could only be
     moved by the strips between them.

     The window is handed in rather than looked up. A view has no window whilst it is being made, and
     asking for one from inside the view hierarchy answers nil at exactly the moment the answer would
     be stored.

     The gesture is simultaneous, which leaves clicks and scrolls to whatever is under it, and it
     starts only after a few points of movement, so a click on a link stays a click.

     The window follows the pointer's position on screen rather than the gesture's own translation.
     Translation is measured inside the window, and a window that is moving underneath the pointer
     makes that measurement chase itself.
     */
    func movesWindowOnDrag(_ window: NSWindow) -> some View {
        modifier(WindowDragging(window: window))
    }
}

private struct WindowDragging: ViewModifier {
    let window: NSWindow

    /// Where the pointer was on screen when the drag began, and where the window was.
    @State private var start: (pointer: CGPoint, origin: CGPoint)?

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(
                DragGesture(minimumDistance: WindowDragging.slack, coordinateSpace: .global)
                    .onChanged { _ in followThePointer() }
                    .onEnded { _ in start = nil }
            )
    }
}

private extension WindowDragging {
    /// Far enough that a click on a link is still a click.
    static let slack: CGFloat = 3

    func followThePointer() {
        let pointer = NSEvent.mouseLocation
        let begin = start ?? (pointer, window.frame.origin)
        if start == nil {
            start = begin
        }

        window.setFrameOrigin(CGPoint(x: begin.origin.x + (pointer.x - begin.pointer.x),
                                      y: begin.origin.y + (pointer.y - begin.pointer.y)))
    }
}
