import CoreGraphics
import Foundation
// clique X Y [mover|direito|arrastar X1]: clique de verdade (mouse), em pontos globais.
let a = CommandLine.arguments
let x = Double(a[1])!, y = Double(a[2])!
let modo = a.count > 3 ? a[3] : "clique"
func ev(_ t: CGEventType, _ px: Double, _ b: CGMouseButton = .left, _ f: CGEventFlags = []) {
    let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: CGPoint(x: px, y: y), mouseButton: b)!
    e.flags = f
    if t != .mouseMoved { e.setIntegerValueField(.mouseEventClickState, value: 1) }
    e.post(tap: .cghidEventTap)
}
switch modo {
case "mover": ev(.mouseMoved, x)
case "direito": ev(.mouseMoved, x); usleep(50_000); ev(.rightMouseDown, x, .right); usleep(60_000); ev(.rightMouseUp, x, .right)
case "arrastar":
    let x1 = Double(a[4])!
    ev(.mouseMoved, x); usleep(100_000)
    ev(.leftMouseDown, x, .left, .maskCommand); usleep(150_000)
    for i in 1...30 { ev(.leftMouseDragged, x + (x1 - x) * Double(i) / 30, .left, .maskCommand); usleep(20_000) }
    usleep(300_000); ev(.leftMouseUp, x1, .left, .maskCommand)
default: ev(.mouseMoved, x); usleep(50_000); ev(.leftMouseDown, x); usleep(60_000); ev(.leftMouseUp, x)
}
