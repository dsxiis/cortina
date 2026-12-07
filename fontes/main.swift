import AppKit
import ServiceManagement

// Só com CORTINA_LOG no ambiente, para testar.
func registrar(_ s: @autoclosure () -> String) {
    if ProcessInfo.processInfo.environment["CORTINA_LOG"] != nil { FileHandle.standardError.write((s() + "\n").data(using: .utf8)!) }
}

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
    private let faixa = Faixa()
    private let veu = Veu()
    // Os ícones escondidos, com a foto da última vez em que estiveram na barra.
    private var itens: [ItemBarra] = []
    private var barraEscura = true
    private var fotografando = false
    private var faixaLigada: Bool { prefs.bool(forKey: "faixa") }
    private var usaFaixa: Bool { faixaLigada && Itens.podeLer }
    private lazy var guarda = AutoCollapsePopupGuard(menuBarItemOwners: {
        Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .accessory }.compactMap(\.bundleIdentifier))
    }, log: { _ in })

    func applicationDidFinishLaunching(_ n: Notification) {
        // Duas Cortinas ao mesmo tempo dão duas bolinhas, duas faixas e dois véus brigando pela barra.
        let id = Bundle.main.bundleIdentifier ?? "local.cortina"
        if NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0 != .current }) {
            registrar("já tem outra Cortina aberta")
            return NSApp.terminate(nil)
        }
        prefs.register(defaults: ["segundos": 10, "passarMouse": true, "faixa": true])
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
        // Clique fora da faixa ou Esc a fecham.
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            // O clique na bolinha também chega aqui (quem desenha a barra é o macOS): esse é dela, abre ou fecha.
            guard let self, self.faixa.aberta, !self.faixa.contem(NSEvent.mouseLocation), !self.emCimaDaSeta() else { return }
            registrar("clique fora em \(NSEvent.mouseLocation)")
            self.fecharFaixa()
        }
        NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if e.keyCode == 53, self?.faixa.aberta == true { registrar("esc"); self?.fecharFaixa() }
        }
        faixa.aoEscolher = { [weak self] in self?.escolheu($0) }
        // As duas permissões da faixa. Sem elas a Cortina abre na própria barra, como antes.
        if faixaLigada, !Itens.podeLer { Itens.pedirLeitura() }
        if faixaLigada, !Itens.podeFotografar { Itens.pedirFoto() }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.barra.telasMudaram() }
        }
        // O macOS leva um instante para colocar os itens na barra. Antes de esconder, a foto deles para a faixa.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.esconderBarra() }
    }

    // MARK: Setinha

    @objc private func clicou() {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true { return abrirMenu() }
        // Passar o mouse acabou de abrir: este clique queria abrir, não fechar.
        let acabouDeAbrir = Date().timeIntervalSince(abriuPassando) < 0.7
        registrar("clicou: evento \(String(describing: e?.type)) faixa \(usaFaixa) escondido \(barra.escondido) aberta \(faixa.aberta)")
        // Com ⌥, abre na própria barra, como antes da faixa.
        // Sem nenhuma foto ainda (a Acessibilidade chegou depois de abrir), abre na barra uma vez:
        // ao fechar, ela fotografa os ícones.
        if usaFaixa, barra.escondido, e?.modifierFlags.contains(.option) != true, !itens.isEmpty || faixa.aberta {
            if !faixa.aberta { abrirFaixa() } else if !acabouDeAbrir { fecharFaixa() }
            return
        }
        if faixa.aberta { fecharFaixa() }
        if barra.escondido { barra.mostrar() }
        else if !acabouDeAbrir { esconderBarra() }
    }

    // MARK: Faixa

    private func abrirFaixa() {
        guard let j = barra.seta.button?.window, let tela = j.screen else { return }
        faixa.abrir(itens, sob: j.frame, tela: tela, alturaDaBarra: alturaDaBarra(tela), escuro: barraEscura, aviso: nil)
        desenhar()
        armar(TimeInterval(prefs.integer(forKey: "segundos")))
    }

    private func fecharFaixa() {
        registrar("fecha a faixa")
        faixa.fechar()
        if barra.escondido { relogio?.invalidate() }
        desenhar()
    }

    private func alturaDaBarra(_ t: NSScreen) -> CGFloat {
        max(t.frame.maxY - t.visibleFrame.maxY, t.safeAreaInsets.top, NSStatusBar.system.thickness)
    }

    // Em pontos com a origem no canto de cima da tela principal, como a acessibilidade usa.
    private func paraCima(_ r: NSRect) -> CGRect {
        CGRect(x: r.minX, y: (NSScreen.screens.first?.frame.maxY ?? 0) - r.maxY, width: r.width, height: r.height)
    }

    // Esconde a barra, mas antes fotografa os ícones que vão sumir, enquanto ainda estão nela.
    private func esconderBarra() {
        guard !barra.escondido else { return }
        // Com o véu, a foto sairia dele, e não da barra: ficam as da última vez.
        guard faixaLigada, Itens.podeLer, !fotografando, !veu.ativo, let j = barra.seta.button?.window, let tela = j.screen else { return barra.esconder() }
        fotografando = true
        let seta = paraCima(j.frame), telaCG = paraCima(tela.frame)
        let faixaDaBarra = CGRect(x: telaCG.minX, y: telaCG.minY, width: telaCG.width, height: alturaDaBarra(tela))
        let antigos = itens
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let lista = Itens.escondidos(seta: seta, tela: telaCG).map { _, i in
                var i = i
                i.antesDaSeta = seta.minX - i.quadro.midX
                return i
            }
            Task { @MainActor [weak self] in
                let (fotos, escuro) = await Itens.fotografar(lista, barra: faixaDaBarra)
                guard let self else { return }
                self.fotografando = false
                // Sem foto nova (sem permissão ou falhou), fica a antiga do mesmo ícone.
                self.itens = fotos.map { i in
                    var i = i
                    if i.imagem == nil { i.imagem = antigos.first { $0.mesmo(i) }?.imagem }
                    return i
                }
                if let escuro { self.barraEscura = escuro }
                registrar("foto \(faixaDaBarra) seta \(seta): " + fotos.map { "\($0.nome) \($0.quadro) \($0.imagem?.size ?? .zero)" }.joined(separator: " | "))
                self.barra.esconder()
            }
        }
    }

    // Clicou num ícone da faixa. Os do sistema (Espelhamento, por exemplo) continuam respondendo escondidos:
    // aperta direto, e o menu abre logo abaixo da faixa. Os dos apps deixam de existir para a acessibilidade
    // quando somem (erro -25201): abre a barra por baixo do véu e clica no ícone lá.
    private func escolheu(_ alvo: ItemBarra) {
        guard let el = alvo.elemento else { return revelar(alvo) }
        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            let deu = Itens.apertar(el)
            registrar("aperta escondido \(alvo.nome): \(deu)")
            if !deu { DispatchQueue.main.async { self?.revelar(alvo) } }
        }
    }

    // Cobre a barra de cada tela com uma foto dela, então mostra a barra, espera o ícone parar e clica nele.
    private func revelar(_ alvo: ItemBarra) {
        relogio?.invalidate()
        let telas = NSScreen.screens.map { t -> (NSRect, CGRect) in
            let h = alturaDaBarra(t)
            let q = NSRect(x: t.frame.minX, y: t.frame.maxY - h, width: t.frame.width, height: h)
            return (q, paraCima(q))
        }
        Task { @MainActor [weak self] in
            var partes: [(NSRect, CGImage)] = []
            for (q, cg) in telas { if let f = await Itens.foto(de: cg) { partes.append((q, f)) } }
            guard let self else { return }
            if partes.count == telas.count { self.veu.cobrir(partes) }
            self.abrirEClicar(alvo)
        }
    }

    private func abrirEClicar(_ alvo: ItemBarra) {
        let antes = Set(CGOnScreenWindowList().onScreenWindows().map(\.number))
        func esperarMenu() { self.esperarMenu(de: alvo.pid, antes: antes) }
        barra.mostrar()
        var ultimo: CGRect?
        let inicio = Date()
        func passo() {
            guard let j = barra.seta.button?.window, let tela = j.screen else { return }
            let seta = paraCima(j.frame), telaCG = paraCima(tela.frame)
            let ponto = CGPoint(x: seta.minX - alvo.antesDaSeta, y: seta.midY)
            let demorou = Date().timeIntervalSince(inicio) > 2.5
            DispatchQueue.global(qos: .userInteractive).async { [weak self] in
                let achado = Itens.noPonto(ponto, de: alvo)
                let deNovo = demorou && achado == nil ? Itens.elemento(de: alvo, seta: seta, tela: telaCG) : nil
                DispatchQueue.main.async {
                    guard let self, !self.barra.escondido else { return }
                    // Parado = o mesmo quadro duas vezes seguidas; deslizando, o menu abriria no meio do caminho.
                    registrar("procura \(alvo.nome) em \(ponto): \(achado.map { "\($0.1)" } ?? "nada")")
                    // A acessibilidade já dá o lugar final enquanto o ícone ainda desliza até ele: o clique
                    // cairia no vizinho. Espera o deslize acabar e pergunta de novo.
                    if let (_, q) = achado, q == ultimo {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                            DispatchQueue.global(qos: .userInteractive).async {
                                // Com o ícone na barra, o elemento dele volta a responder ao apertar.
                                if let (el, r) = Itens.noPonto(ponto, de: alvo), Itens.apertar(el) { return registrar("apertou \(alvo.nome) em \(r)") }
                                registrar("clica \(alvo.nome) em \(q)")
                                Itens.clicar(em: CGPoint(x: q.midX, y: q.midY))
                            }
                            esperarMenu()
                        }
                        return
                    }
                    if let deNovo { Itens.apertar(deNovo); return esperarMenu() }
                    // Não achou: tira o véu e deixa a barra aberta para clicar com a mão.
                    if demorou { self.veu.tirar(depois: 0); return self.armar(TimeInterval(self.prefs.integer(forKey: "segundos"))) }
                    ultimo = achado?.1
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { passo() }
                }
            }
        }
        passo()
    }

    // Fecha a barra assim que o menu do ícone fecha. Se em 3 s nenhum menu abriu (o app abriu uma janela), fecha também.
    // Fechar a barra com o menu aberto tira o ícone de baixo dele, e o menu pula ou some: por isso o menu é
    // procurado na lista de janelas, entre as que não existiam antes do clique.
    private func esperarMenu(de pid: pid_t, antes: Set<Int>, desde inicio: Date = Date(), viu: Bool = false) {
        relogio?.invalidate()
        relogio = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: false) { [weak self] _ in
            guard let self else { return }
            guard !self.barra.escondido else { return self.veu.tirar(depois: 0) }
            let aberto = self.menuAberto(de: pid, antes: antes) || NSEvent.pressedMouseButtons != 0
            if aberto, !viu { registrar("menu abriu") }
            let passou = Date().timeIntervalSince(inicio)
            if (aberto && passou < 600) || (!viu && passou < 3) { return self.esperarMenu(de: pid, antes: antes, desde: inicio, viu: viu || aberto) }
            registrar("menu fechou")
            self.esconderBarra()
            self.veu.tirar(depois: 0.9)
        }
    }

    // Uma janela nova de menu, ou do app dono do ícone pendurada na barra (um popover).
    private func menuAberto(de pid: pid_t, antes: Set<Int>) -> Bool {
        let meu = ProcessInfo.processInfo.processIdentifier
        let bandas = AutoCollapsePopupGuard.screenDisplays().map(\.menuBarBand)
        return CGOnScreenWindowList().onScreenWindows().contains { j in
            guard j.ownerPID != meu, !antes.contains(j.number) else { return false }
            if j.layer == AutoCollapsePopupGuard.popUpMenuLayer { return true }
            return j.ownerPID == pid && bandas.contains { AutoCollapsePopupGuard.hangs(j.frame, from: $0) }
        }
    }

    private var estilo: Estilo { Estilo(rawValue: prefs.string(forKey: "estilo") ?? "") ?? .setinha }

    // Invisível só com a barra fechada e o mouse longe dela, para dar para achar a setinha.
    private var deveSumir: Bool { prefs.bool(forKey: "invisivel") && barra.escondido && !faixa.aberta && telaDaBarra() == nil }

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
            if self.telaDaBarra() != nil || self.faixa.contem(NSEvent.mouseLocation) || NSEvent.pressedMouseButtons != 0 || self.guarda.defersCollapse() { self.armar(1.5) }
            else if self.faixa.aberta { registrar("tempo"); self.fecharFaixa() }
            else { self.esconderBarra() }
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
        guard barra.escondido, !faixa.aberta, prefs.bool(forKey: "passarMouse"), emCimaDaSeta() else { passagem?.invalidate(); passagem = nil; return }
        guard passagem == nil else { return }
        passagem = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.passagem = nil
            guard self.barra.escondido, self.emCimaDaSeta() else { return }
            self.abriuPassando = Date()
            if self.usaFaixa { if !self.faixa.aberta { self.abrirFaixa() } } else { self.barra.mostrar() }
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
        let formatos = NSMenu()
        for (faixa, t) in [(false, texto("Na própria barra", "In the menu bar")),
                           (true, texto("Numa faixa embaixo da barra (⌥-clique abre na barra)", "In a strip below the menu bar (⌥-click opens in the bar)"))] {
            let i = item(t, #selector(trocarFormato(_:)), faixa == faixaLigada)
            i.representedObject = faixa
            formatos.addItem(i)
        }
        m.addItem(withTitle: texto("Onde mostrar os escondidos", "Where to show hidden icons"), action: nil, keyEquivalent: "").submenu = formatos
        if faixaLigada, !Itens.podeLer {
            m.addItem(item(texto("Liberar Acessibilidade para a faixa…", "Allow Accessibility for the strip…"), #selector(liberarLeitura), false))
        } else if faixaLigada, !Itens.podeFotografar {
            m.addItem(item(texto("Liberar Gravação de Tela para ver os ícones…", "Allow Screen Recording to see the icons…"), #selector(liberarFoto), false))
        }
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

    @objc private func trocarFormato(_ i: NSMenuItem) {
        guard let faixa = i.representedObject as? Bool, faixa != faixaLigada else { return }
        prefs.set(faixa, forKey: "faixa")
        fecharFaixa()
        if faixa, !Itens.podeLer { Itens.pedirLeitura() }
        else if faixa, !Itens.podeFotografar { Itens.pedirFoto() }
    }

    @objc private func liberarLeitura() {
        Itens.pedirLeitura()
        abrirAjuste("Privacy_Accessibility")
    }

    // A Gravação de Tela só passa a valer depois de abrir a Cortina de novo.
    @objc private func liberarFoto() {
        Itens.pedirFoto()
        abrirAjuste("Privacy_ScreenCapture")
    }

    private func abrirAjuste(_ painel: String) {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(painel)") { NSWorkspace.shared.open(u) }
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
