import AppKit
// sonda NOME SEMENTE: cria um item com essa posição pedida, diz onde caiu e sai.
let a = CommandLine.arguments
let nome = a[1], semente = Double(a[2])!
UserDefaults.standard.set(semente, forKey: "NSStatusItem Preferred Position \(nome)")
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let item = NSStatusBar.system.statusItem(withLength: 14)
item.autosaveName = nome
item.button?.title = "T"
let fica = a.count > 3 ? Double(a[3])! : 0
DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
    let f = item.button?.window?.frame ?? .zero
    print("\(nome) semente \(semente): x \(Int(f.minX)) w \(Int(f.width)) tela \(item.button?.window?.screen?.localizedName ?? "?")")
    DispatchQueue.main.asyncAfter(deadline: .now() + fica) {
        NSStatusBar.system.removeStatusItem(item)
        exit(0)
    }
}
app.run()
