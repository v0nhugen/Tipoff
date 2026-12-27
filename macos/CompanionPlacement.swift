import Foundation

struct CompanionPlacement {
    let frame: CGRect
    let ball: CGRect // Native bottom-left coordinates inside the window.
    let bubbleY: CGFloat // CSS top-left coordinates.
    let bubbleHeight: CGFloat
    let bubbleWidth: CGFloat
    let tailX: CGFloat
    let vertical: String
}

// Preserve the ball's screen position; make the speech bubble use the room around it.
func companionPlacement(center: CGPoint, screen: CGRect, open: Bool, requestedHeight: CGFloat) -> CompanionPlacement {
    let padding: CGFloat = 16
    let size: CGFloat = 80
    let anchor: CGFloat = padding + size / 2
    let cx = max(screen.minX + anchor, min(center.x, screen.maxX - anchor))
    let cy = max(screen.minY + anchor, min(center.y, screen.maxY - anchor))
    guard open else {
        return CompanionPlacement(frame: CGRect(x: cx-anchor, y: cy-anchor, width: 112, height: 112),
                                  ball: CGRect(x: padding, y: padding, width: size, height: size),
                                  bubbleY: 0, bubbleHeight: 0, bubbleWidth: 320, tailX: 40, vertical: "above")
    }
    let width = min(352, screen.width)
    let roomAbove = screen.maxY - cy + anchor
    let roomBelow = cy - screen.minY + anchor
    let above = roomAbove >= roomBelow
    let desired = requestedHeight.isFinite ? max(300, min(2000, requestedHeight)) : 300
    let height = min(desired, above ? roomAbove : roomBelow)
    let extendRight = cx < screen.midX
    let preferredX = extendRight ? cx - anchor : cx - (width - anchor)
    let x = max(screen.minX, min(preferredX, screen.maxX - width))
    let y = above ? cy - anchor : cy + anchor - height
    let frame = CGRect(x: x, y: y, width: width, height: height)
    let ball = CGRect(x: cx-x-size/2, y: cy-y-size/2, width: size, height: size)
    let bubbleWidth = max(80, width - padding*2)
    let tailX = max(16, min(ball.midX - padding, bubbleWidth - 16))
    return CompanionPlacement(frame: frame, ball: ball, bubbleY: above ? padding : padding + size + 12,
                              bubbleHeight: max(0, height - 124), bubbleWidth: bubbleWidth,
                              tailX: tailX, vertical: above ? "above" : "below")
}
