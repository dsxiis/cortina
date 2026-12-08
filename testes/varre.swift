import AppKit
// varre X0 X1 Y: lista, pela acessibilidade, os itens da barra de menu entre X0 e X1 (pontos globais).
let sys = AXUIElementCreateSystemWide()
let a = CommandLine.arguments
let x0 = Double(a[1])!, x1 = Double(a[2])!, y = Float(a.count > 3 ? a[3] : "12")!
var x = x0, ult = ""
while x < x1 {
    var v: AXUIElement?
    if AXUIElementCopyElementAtPosition(sys, Float(x), y, &v) == .success, let el = v {
        var p: CFTypeRef?, s: CFTypeRef?, d: CFTypeRef?, r: CFTypeRef?
        var pid: pid_t = 0
        AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &p)
        AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &s)
        AXUIElementCopyAttributeValue(el, kAXDescriptionAttribute as CFString, &d)
        AXUIElementCopyAttributeValue(el, kAXRoleAttribute as CFString, &r)
        AXUIElementGetPid(el, &pid)
        var pt = CGPoint.zero, sz = CGSize.zero
        if let p { AXValueGetValue(p as! AXValue, .cgPoint, &pt) }
        if let s { AXValueGetValue(s as! AXValue, .cgSize, &sz) }
        let nome = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "?"
        if (r as? String) == "AXMenuBarItem" {
            let l = "\(Int(pt.x)) w\(Int(sz.width)) \(nome) \((d as? String) ?? "")"
            if l != ult { print(l); ult = l }
        }
    }
    x += 3
}
