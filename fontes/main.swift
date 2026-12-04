import AppKit
import ServiceManagement

// Português ou inglês, conforme o idioma do Mac.
func texto(_ pt: String, _ en: String) -> String {
    Locale.preferredLanguages.first?.hasPrefix("pt") == true ? pt : en
}

final class Cortina: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let prefs = UserDefaults.standard
    private var barra: Barra!
    private var relogio: Timer?
    private var passagem: Timer?
    private var abriuPassando = Date.distantPast
    private var sumida = false
    private lazy var tampa: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .popUpMenu
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = false
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        return p
    }()
    private lazy var guarda = AutoCollapsePopupGuard(menuBarItemOwners: {
        Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .accessory }.compactMap(\.bundleIdentifier))
    }, log: { _ in })

    func applicationDidFinishLaunching(_ n: Notification) {
        prefs.register(defaults: ["segundos": 10, "passarMouse": true])
        barra = Barra()
        barra.aoMudar = { [weak self] in self?.mudou() }
        let botao = barra.seta.button!
        botao.target = self
        botao.action = #selector(clicou)
        botao.sendAction(on: [.leftMouseUp, .rightMouseUp])
        desenhar()
        NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in self?.mouseAndou() }
        // O clique pode ter trocado a tela ativa, e o vão muda com ela.
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self?.tampar() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.barra.telasMudaram() }
        }
        // O macOS leva um instante para colocar os itens na barra.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.barra.esconder() }
    }

    // MARK: Setinha

    @objc private func clicou() {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true { return abrirMenu() }
        if barra.escondido { barra.mostrar() }
        // Passar o mouse acabou de abrir: este clique queria abrir, não fechar.
        else if Date().timeIntervalSince(abriuPassando) > 0.7 { barra.esconder() }
    }

    private var estilo: Estilo { Estilo(rawValue: prefs.string(forKey: "estilo") ?? "") ?? .setinha }

    // Invisível só com a barra fechada e o mouse longe dela, para dar para achar a setinha.
    private var deveSumir: Bool { prefs.bool(forKey: "invisivel") && barra.escondido && telaDaBarra() == nil }

    private func desenhar() {
        sumida = deveSumir
        if barra.seta.length != estilo.largura { barra.seta.length = estilo.largura }
        barra.seta.button?.image = sumida ? Estilo.vazia : estilo.imagem(escondido: barra.escondido)
        barra.seta.button?.setAccessibilityLabel(barra.escondido ? texto("Mostrar ícones", "Show icons") : texto("Esconder ícones", "Hide icons"))
    }

    private func mudou() {
        desenhar()
        tampar()
        relogio?.invalidate()
        guard !barra.escondido else { return }
        guarda.reset()
        armar(TimeInterval(prefs.integer(forKey: "segundos")))
    }

    // MARK: Fechar sozinha

    private func armar(_ s: TimeInterval) {
        relogio?.invalidate()
        guard s > 0 else { return }
        relogio = Timer.scheduledTimer(withTimeInterval: s, repeats: false) { [weak self] _ in
            guard let self else { return }
            if self.telaDaBarra() != nil || NSEvent.pressedMouseButtons != 0 || self.guarda.defersCollapse() { self.armar(1.5) }
            else { self.barra.esconder() }
        }
    }

    // MARK: Passar o mouse

    // A tela em que o mouse está em cima da barra de menu, se estiver.
    private func telaDaBarra() -> NSScreen? {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.first {
            let altura = max($0.frame.maxY - $0.visibleFrame.maxY, $0.safeAreaInsets.top, NSStatusBar.system.thickness)
            return p.x >= $0.frame.minX && p.x < $0.frame.maxX && p.y <= $0.frame.maxY && p.y >= $0.frame.maxY - altura
        }
    }

    // A barra se repete em cada tela; a distância até a borda direita é a mesma em todas.
    private func emCimaDaSeta() -> Bool {
        guard let tela = telaDaBarra(), let j = barra.seta.button?.window, let telaDaSeta = j.screen else { return false }
        let x = tela.frame.maxX - NSEvent.mouseLocation.x
        return x >= telaDaSeta.frame.maxX - j.frame.maxX && x <= telaDaSeta.frame.maxX - j.frame.minX
    }

    // O macOS acende o espaçador inteiro quando se clica nele. Com o mouse em cima do vão,
    // uma janela transparente recebe o clique no lugar dele.
    private func tampar() {
        let x = NSEvent.mouseLocation.x
        guard let tela = telaDaBarra(), let v = barra.vao, x >= v.minX, x < v.maxX else { return tampa.orderOut(nil) }
        let altura = max(v.height, tela.frame.maxY - tela.visibleFrame.maxY)
        tampa.setFrame(NSRect(x: v.minX, y: tela.frame.maxY - altura, width: v.width, height: altura), display: false)
        tampa.orderFrontRegardless()
    }

    private func mouseAndou() {
        if deveSumir != sumida { desenhar() }
        tampar()
        guard barra.escondido, prefs.bool(forKey: "passarMouse"), emCimaDaSeta() else { passagem?.invalidate(); passagem = nil; return }
        guard passagem == nil else { return }
        passagem = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.passagem = nil
            guard self.barra.escondido, self.emCimaDaSeta() else { return }
            self.abriuPassando = Date()
            self.barra.mostrar()
        }
    }

    // MARK: Menu do botão direito

    private func abrirMenu() {
        let m = NSMenu()
        m.delegate = self
        let dica = m.addItem(withTitle: texto("Segure ⌘ e arraste: à esquerda da setinha, esconde", "Hold ⌘ and drag icons left of the arrow to hide them"), action: nil, keyEquivalent: "")
        dica.isEnabled = false
        m.addItem(.separator())
        let tempos = NSMenu()
        for (s, t) in [(5, texto("Depois de 5 segundos", "After 5 seconds")), (10, texto("Depois de 10 segundos", "After 10 seconds")), (30, texto("Depois de 30 segundos", "After 30 seconds")), (0, texto("Nunca", "Never"))] {
            let i = item(t, #selector(tempo(_:)), prefs.integer(forKey: "segundos") == s)
            i.tag = s
            tempos.addItem(i)
        }
        let fechar = m.addItem(withTitle: texto("Esconder sozinha", "Hide automatically"), action: nil, keyEquivalent: "")
        fechar.submenu = tempos
        let estilos = NSMenu()
        for e in Estilo.allCases {
            let i = item(e.nome, #selector(trocarEstilo(_:)), e == estilo)
            i.representedObject = e.rawValue
            i.image = e.imagem(escondido: true)
            estilos.addItem(i)
        }
        estilos.addItem(.separator())
        estilos.addItem(item(texto("Invisível (aparece com o mouse na barra)", "Invisible (shows when the pointer is on the menu bar)"), #selector(alternarInvisivel), prefs.bool(forKey: "invisivel")))
        m.addItem(withTitle: texto("Estilo da setinha", "Arrow style"), action: nil, keyEquivalent: "").submenu = estilos
        m.addItem(item(texto("Abrir ao passar o mouse", "Show on hover"), #selector(alternarMouse), prefs.bool(forKey: "passarMouse")))
        m.addItem(item(texto("Abrir junto com o Mac", "Open at login"), #selector(alternarInicio), SMAppService.mainApp.status == .enabled))
        m.addItem(.separator())
        m.addItem(withTitle: texto("Sair da Cortina", "Quit Cortina"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        barra.seta.menu = m
        barra.seta.button?.performClick(nil)
    }

    // Com um menu preso ao item, o clique comum também o abriria.
    func menuDidClose(_ menu: NSMenu) { DispatchQueue.main.async { self.barra.seta.menu = nil } }

    private func item(_ t: String, _ a: Selector, _ ligado: Bool) -> NSMenuItem {
        let i = NSMenuItem(title: t, action: a, keyEquivalent: "")
        i.target = self
        i.state = ligado ? .on : .off
        return i
    }

    @objc private func tempo(_ i: NSMenuItem) {
        prefs.set(i.tag, forKey: "segundos")
        if !barra.escondido { armar(TimeInterval(i.tag)) }
    }

    @objc private func trocarEstilo(_ i: NSMenuItem) {
        prefs.set(i.representedObject, forKey: "estilo")
        desenhar()
    }

    @objc private func alternarInvisivel() {
        prefs.set(!prefs.bool(forKey: "invisivel"), forKey: "invisivel")
        desenhar()
    }

    @objc private func alternarMouse() { prefs.set(!prefs.bool(forKey: "passarMouse"), forKey: "passarMouse") }

    @objc private func alternarInicio() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            NSApp.activate()
            NSAlert(error: error).runModal()
        }
    }
}

// Só o próprio app pode se registrar para abrir com o Mac: Cortina --abrir-com-mac
if CommandLine.arguments.contains("--abrir-com-mac") {
    do { try SMAppService.mainApp.register() } catch { print(error.localizedDescription) }
    print(SMAppService.mainApp.status == .enabled ? "ligado" : "desligado")
    exit(0)
}

let app = NSApplication.shared
let cortina = Cortina()
app.delegate = cortina
app.setActivationPolicy(.accessory)
app.run()
