import Foundation

func runCompanionPlacementTests() {
    let screen = CGRect(x: 0, y: 25, width: 1440, height: 875)
    let cases: [(CGPoint, String)] = [
        (CGPoint(x: 60, y: 90), "above"),
        (CGPoint(x: 1380, y: 90), "above"),
        (CGPoint(x: 60, y: 835), "below"),
        (CGPoint(x: 1380, y: 835), "below"),
        (CGPoint(x: 720, y: 400), "above")
    ]
    for (center, side) in cases {
        let open = companionPlacement(center: center, screen: screen, open: true, requestedHeight: 600)
        precondition(screen.contains(open.frame), "Open window stays on screen: \(open.frame)")
        precondition(open.vertical == side, "Bubble chooses available vertical space")
        let actual = CGPoint(x: open.frame.minX+open.ball.midX, y: open.frame.minY+open.ball.midY)
        precondition(abs(actual.x-center.x)<0.01 && abs(actual.y-center.y)<0.01, "Ball stays fixed while bubble changes side")
        precondition(open.ball.minX >= 16 && open.ball.maxX <= open.frame.width-16, "Ball inside window")
        precondition((16...(open.bubbleWidth-16)).contains(open.tailX), "Tail stays inside bubble")
        precondition(abs(open.tailX+16-open.ball.midX)<0.01, "Tail points toward ball")
        if side == "above" {
            precondition(open.ball.minY == 16 && open.bubbleY == 16, "Above bubble and lower ball")
        } else {
            precondition(abs(open.frame.height-open.ball.maxY-16)<0.01 && open.bubbleY == 108, "Below bubble and upper ball")
        }
        let closed = companionPlacement(center: actual, screen: screen, open: false, requestedHeight: 600)
        precondition(closed.frame.width == 112 && closed.frame.height == 112, "Closed window is only the ball area")
        precondition(abs(closed.frame.minX+closed.ball.midX-center.x)<0.01 && abs(closed.frame.minY+closed.ball.midY-center.y)<0.01, "Closing does not move ball")
    }
    let left = companionPlacement(center: CGPoint(x: 60, y: 90), screen: screen, open: true, requestedHeight: 450)
    let right = companionPlacement(center: CGPoint(x: 1380, y: 90), screen: screen, open: true, requestedHeight: 450)
    precondition(left.ball.midX < left.frame.width/2 && right.ball.midX > right.frame.width/2, "Bubble extends toward screen center")
    let secondScreen = CGRect(x: -1920, y: -100, width: 1920, height: 1080)
    let second = companionPlacement(center: CGPoint(x: -1800, y: 800), screen: secondScreen, open: true, requestedHeight: 800)
    precondition(secondScreen.contains(second.frame) && second.vertical == "below", "Negative-origin secondary display")
    let small = CGRect(x: 0, y: 0, width: 360, height: 600)
    let capped = companionPlacement(center: CGPoint(x: 180, y: 300), screen: small, open: true, requestedHeight: 2000)
    precondition(small.contains(capped.frame) && capped.frame.height < 2000, "Long bubble caps to available space")
    let clamped = companionPlacement(center: CGPoint(x: -1000, y: 2000), screen: small, open: true, requestedHeight: 400)
    precondition(small.contains(clamped.frame), "Removed monitor/off-screen position is recovered")
    print("Passed: adaptive bubble positioning, screen corners, fixed ball anchor, tail alignment, long messages and secondary displays.")
}
