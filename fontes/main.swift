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
    private let palco = Palco()
    // Os ícones escondidos, com a foto e o lugar da última vez em que estiveram na barra.
    private var itens: [ItemBarra] = []
    // A barra fechada de cada tela, pelo quadro da tela: o fundo por onde os ícones passam.
    private struct Vazia {
        let foto: CGImage
        let banda: NSRect
        let muro: CGFloat
        let papel: URL?
        let quando: Date
    }
    private var vazias: [String: Vazia] = [:]
    private var fotosDe = Date.distantPast
    private var fotografando = false
    // Cada abrir ou fechar ganha um número; o que ainda estava esperando de um anterior desiste.
    private var rodada = 0
    // Abrindo: a foto ainda está sendo preparada e a barra ainda conta como fechada. Passar o mouse começa a
    // abrir e o clique chega logo depois; sem isto, ele abria de novo e a foto piscava.
    private var abrindo = false
    // Clicou enquanto a barra ainda procurava o lugar dos espaçadores ao fechar: abre quando ela terminar.
    private var abrirDepois = false
    // Do clique de fechar até a foto sair: um clique nesse meio-tempo fecharia de novo, sem foto.
    private var fechando = false {
        didSet { if fechando { fechouEm = Date() } }
    }
    private var fechouEm = Date.distantPast
    // Se algo der errado no meio, depois disto a Cortina volta a aceitar cliques.
    private var fechandoDeVerdade: Bool { fechando && Date().timeIntervalSince(fechouEm) < 7 }
    // Acessibilidade acha os ícones; Gravação de Tela os fotografa. Sem as duas, eles entram deslizando.
    private var anima: Bool { Itens.podeLer && Itens.podeFotografar }
    private lazy var guarda = AutoCollapsePopupGuard(menuBarItemOwners: {
        Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .accessory }.compactMap(\.bundleIdentifier))
    }, log: { _ in })

    func applicationDidFinishLaunching(_ n: Notification) {
        // Duas Cortinas ao mesmo tempo dão duas bolinhas e duas fotos brigando pela barra. A mais nova fica:
        // ao reinstalar, a antiga pode ainda estar fechando.
        let id = Bundle.main.bundleIdentifier ?? "local.cortina"
        for outra in NSRunningApplication.runningApplications(withBundleIdentifier: id) where outra != .current {
            registrar("fecha a outra Cortina, \(outra.processIdentifier)")
            outra.terminate()
        }
        prefs.register(defaults: ["segundos": 10, "passarMouse": true])
        // A faixa embaixo da barra (1.1 e 1.2) saiu.
        prefs.removeObject(forKey: "faixa")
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
        if !Itens.podeLer { Itens.pedirLeitura() }
        if !Itens.podeFotografar { Itens.pedirFoto() }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.barra.telasMudaram() }
        }
        // O macOS leva um instante para colocar os itens na barra. Antes de esconder, a foto deles.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.esconderBarra() }
    }

    // MARK: Setinha

    @objc private func clicou() {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true { return abrirMenu() }
        // Passar o mouse acabou de abrir: este clique queria abrir, não fechar.
        let acabouDeAbrir = Date().timeIntervalSince(abriuPassando) < 0.7
        registrar("clicou: escondido \(barra.escondido)")
        if abrindo { return }
        if fechandoDeVerdade || (barra.ocupada && !barra.escondido) {
            abrirDepois = true
            return
        }
        if barra.escondido { abrirBarra() }
        else if !acabouDeAbrir { esconderBarra() }
    }

    private func alturaDaBarra(_ t: NSScreen) -> CGFloat {
        max(t.frame.maxY - t.visibleFrame.maxY, t.safeAreaInsets.top, NSStatusBar.system.thickness)
    }

    // Em pontos com a origem no canto de cima da tela principal, como a acessibilidade usa.
    private func paraCima(_ r: NSRect) -> CGRect {
        CGRect(x: r.minX, y: (NSScreen.screens.first?.frame.maxY ?? 0) - r.maxY, width: r.width, height: r.height)
    }

    // MARK: Ícones aparecendo no lugar
    //
    // Cada foto de tela acende o aviso de gravação do macOS (o pontinho depois do relógio), e o aviso empurra
    // todos os ícones uns 3 pt para o lado por alguns segundos. Por isso a Cortina fotografa o mínimo: o fundo
    // da barra fica guardado, e os ícones só são fotografados de novo quando mudam.

    // Em cada tela, a barra da borda esquerda até a setinha (que fica à mesma distância da borda direita em
    // todas) e o x da setinha.
    private func trechos() -> [(tela: NSScreen, quadro: NSRect, setaX: CGFloat)]? {
        guard let j = barra.seta.button?.window, let telaDaSeta = j.screen else { return nil }
        let daBorda = telaDaSeta.frame.maxX - j.frame.minX
        return NSScreen.screens.map { t in
            let h = alturaDaBarra(t), setaX = t.frame.maxX - daBorda
            return (t, NSRect(x: t.frame.minX, y: t.frame.maxY - h, width: setaX - t.frame.minX, height: h), setaX)
        }
    }

    private func chave(_ t: NSScreen) -> String { "\(t.frame)" }

    // Onde acabam os menus do app da frente em cada tela. Os ícones escondidos esperam ali e vêm deslizando
    // dali até a setinha; entre os dois, a barra é só fundo. Os menus se repetem a partir da borda esquerda.
    private func muros() -> [String: CGFloat] {
        let fim = Itens.fimDosMenus()
        let tela = fim.flatMap { x in NSScreen.screens.first { $0.frame.minX <= x && x < $0.frame.maxX } }
        let recuo = fim.map { $0 - (tela?.frame.minX ?? 0) } ?? 0
        return Dictionary(uniqueKeysWithValues: NSScreen.screens.map { (chave($0), $0.frame.minX + recuo) })
    }

    private func papel(_ t: NSScreen) -> URL? { NSWorkspace.shared.desktopImageURL(for: t) }

    // A barra guardada serve se a tela, a setinha e o fundo de tela são os mesmos, se os menus de quando
    // ela foi fotografada acabavam antes dos de agora, e se tem menos de uma hora.
    private func vaziaQueServe(_ t: NSScreen, banda: NSRect, muro: CGFloat) -> Vazia? {
        guard let v = vazias[chave(t)], v.banda == banda, v.muro <= muro + 0.5, v.papel == papel(t),
              Date().timeIntervalSince(v.quando) < 3600 else { return nil }
        return v
    }

    private var comFoto: [ItemBarra] { itens.filter { !$0.fotos.isEmpty } }

    // A cena de cada tela: do fim dos menus até a setinha, o fundo guardado, e os ícones no lugar deles.
    private func cenas(_ partes: [(tela: NSScreen, quadro: NSRect, setaX: CGFloat)], muros: [String: CGFloat], lista: [ItemBarra]) -> [Palco.Cena]? {
        var cenas: [Palco.Cena] = []
        for (t, banda, setaX) in partes {
            let muro = muros[chave(t)] ?? banda.minX
            guard let v = vaziaQueServe(t, banda: banda, muro: muro) else { return nil }
            let inicio = max(banda.minX, muro - 4)
            let q = NSRect(x: inicio, y: banda.minY, width: setaX - inicio, height: banda.height)
            let escala = CGFloat(v.foto.width) / banda.width
            guard q.width > 0, let fundo = v.foto.cropping(to: CGRect(x: (inicio - banda.minX) * escala, y: 0, width: q.width * escala, height: CGFloat(v.foto.height))) else { return nil }
            var c = Palco.Cena(quadro: q, fundo: fundo)
            c.setaX = setaX
            c.icones = lista.enumerated().compactMap { n, i in
                guard let f = i.fotos[chave(t)] ?? i.fotos.values.first else { return nil }
                return (n, f.imagem, NSRect(x: setaX + f.lugar.minX - q.minX, y: (q.height - f.lugar.height) / 2, width: f.lugar.width, height: f.lugar.height))
            }
            cenas.append(c)
        }
        return cenas
    }

    // A barra de cada tela, fotografada ao mesmo tempo: uma depois da outra atrasava a abertura.
    private func fotosDasBarras(_ partes: [(tela: NSScreen, quadro: NSRect, setaX: CGFloat)]) async -> [String: CGImage] {
        let pedidos = partes.map { (chave($0.tela), paraCima($0.quadro)) }
        return await withTaskGroup(of: (String, CGImage?).self) { g in
            for (k, r) in pedidos { g.addTask { (k, await Itens.foto(de: r)) } }
            var fotos: [String: CGImage] = [:]
            for await (k, f) in g { if let f { fotos[k] = f } }
            return fotos
        }
    }

    // Quanto tempo o macOS leva para os ícones pararem por baixo da foto (medido no 27.2.1, com folga).
    private static let tempoAbrindo: TimeInterval = 1.0
    private static let tempoFechando: TimeInterval = 0.7

    private func depois(_ s: TimeInterval, rodada r: Int, _ feito: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + s) { [weak self] in if self?.rodada == r { feito() } }
    }

    // Abre com o fundo da barra por cima, onde os ícones crescem no lugar; por baixo, o macOS os traz deslizando.
    private func abrirBarra() {
        guard barra.escondido, !abrindo else { return }
        // Abrir vence um fechamento ainda em andamento: o que ele esperava desiste com a rodada nova.
        fechando = false
        abrirDepois = false
        rodada += 1
        let r = rodada, lista = comFoto
        guard anima, !lista.isEmpty, let partes = trechos() else { return barra.mostrar() }
        let muro = muros()
        abrindo = true
        Task { @MainActor in
            defer { abrindo = false }
            let faltam = partes.filter { vaziaQueServe($0.tela, banda: $0.quadro, muro: muro[chave($0.tela)] ?? $0.quadro.minX) == nil }
            if !faltam.isEmpty {
                registrar("fotografa a barra")
                let fotos = await fotosDasBarras(faltam)
                for p in faltam {
                    if let f = fotos[chave(p.tela)] { vazias[chave(p.tela)] = Vazia(foto: f, banda: p.quadro, muro: muro[chave(p.tela)] ?? p.quadro.minX, papel: papel(p.tela), quando: Date()) }
                }
            }
            guard rodada == r, barra.escondido else { return }
            guard let cenas = cenas(partes, muros: muro, lista: lista) else { return barra.mostrar() }
            palco.mostrar(cenas, entrando: true)
            barra.mostrar()
            depois(Self.tempoAbrindo, rodada: r) { [weak self] in self?.conferirAoAbrir(r, lista: lista) }
        }
    }

    // Os ícones guardados são de quando a barra fechou. Se um app abriu ou fechou depois, os de verdade não
    // batem com a foto: antes de tirá-la, ela se ajeita até ficar igual à barra.
    private func conferirAoAbrir(_ r: Int, lista: [ItemBarra]) {
        guard let j = barra.seta.button?.window, let tela = j.screen else { return palco.tirar() }
        let seta = paraCima(j.frame), telaCG = paraCima(tela.frame)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let agora = Itens.escondidos(seta: seta, tela: telaCG)
            DispatchQueue.main.async {
                guard let self, self.rodada == r else { return }
                // Lista vazia é a acessibilidade que falhou, não a barra que esvaziou.
                guard !agora.isEmpty else { return self.palco.tirar() }
                var desvio: [Int: CGFloat] = [:]
                var usados = Set<Int>()
                for (n, v) in lista.enumerated() {
                    // A largura muda 1 ou 2 pt de uma tela para a outra (a pílula do Espelhamento): só conta como outro ícone se mudar muito.
                    guard let k = agora.indices.first(where: { !usados.contains($0) && agora[$0].mesmo(v) }), abs(agora[k].quadro.width - v.quadro.width) < 4 else { continue }
                    desvio[n] = agora[k].quadro.minX - seta.minX - v.daSeta
                    usados.insert(k)
                }
                let novos = agora.indices.filter { !usados.contains($0) }.map { (x: agora[$0].quadro.minX - seta.minX, largura: agora[$0].quadro.width) }
                guard desvio.count < lista.count || !novos.isEmpty || desvio.values.contains(where: { abs($0) >= 0.5 }) else { return self.palco.tirar() }
                registrar("ícones mudaram ao abrir: \(novos.count) novos, \(lista.count - desvio.count) saíram, \(desvio.values.filter { abs($0) >= 0.5 }.count) andaram")
                self.palco.rearrumar(desvio: desvio, novos: novos)
                self.depois(Palco.tempoRearrumando, rodada: r) { [weak self] in self?.palco.tirar() }
            }
        }
    }

    // Fecha com o fundo da barra por cima e os ícones nele, que encolhem e somem no lugar enquanto o
    // macOS os leva embora por baixo. Sem fundo guardado, fecha como antes.
    // `refazer`: os ícones mudaram de ordem enquanto a barra estava aberta (um arrastado com ⌘, um app novo).
    // O macOS renumera as posições, e a guardada do espaçador deixaria um ícone entre ele e a setinha, à
    // mostra até a Cortina achar o lugar de novo. Então ela procura o lugar já ao fechar, por baixo da foto.
    private func fecharComPalco(_ r: Int, refazer: Bool = false) {
        if refazer { barra.esquecerLugares() }
        let lista = comFoto
        guard anima, !lista.isEmpty, let partes = trechos(), let cenas = cenas(partes, muros: muros(), lista: lista) else {
            fechando = false
            return barra.esconder()
        }
        palco.mostrar(cenas, entrando: false)
        barra.esconder()
        // A foto só sai com os espaçadores no lugar: procurar leva de 0,2 s a uns 3 s.
        func esperar(_ restam: Int) {
            depois(0.2, rodada: r) { [weak self] in
                guard let self else { return }
                if (self.barra.escondido && !self.barra.ocupada) || restam == 0 {
                    self.fechando = false
                    if self.abrirDepois {
                        self.abrirDepois = false
                        return self.abrirBarra()
                    }
                    self.depois(refazer ? 0.3 : 0, rodada: r) { self.palco.tirar() }
                } else { esperar(restam - 1) }
            }
        }
        depois(Self.tempoFechando - 0.2, rodada: r) { esperar(25) }
    }

    // Esconde a barra, mas antes vê quais ícones vão sumir e, se mudaram, fotografa-os enquanto estão nela.
    private func esconderBarra() {
        // Já fechando (o fechar sozinho pode chegar no meio): recomeçar cancelaria a espera da foto.
        guard !barra.escondido, !fechandoDeVerdade else { return }
        rodada += 1
        let r = rodada
        palco.tirar(devagar: false)
        guard Itens.podeLer, !fotografando, let j = barra.seta.button?.window, let tela = j.screen else { return barra.esconder() }
        fotografando = true
        fechando = true
        let seta = paraCima(j.frame), telaCG = paraCima(tela.frame)
        let bandaDaSeta = CGRect(x: telaCG.minX, y: telaCG.minY, width: telaCG.width, height: alturaDaBarra(tela))
        // A barra de cada tela, e quanto a setinha dela está deslocada da desta.
        let telas = NSScreen.screens.map { t -> (String, CGRect, CGFloat) in
            let b = paraCima(NSRect(x: t.frame.minX, y: t.frame.maxY - alturaDaBarra(t), width: t.frame.width, height: alturaDaBarra(t)))
            return (chave(t), b, t.frame.maxX - tela.frame.maxX)
        }
        let antigos = itens
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let lista = Itens.escondidos(seta: seta, tela: telaCG).map { i -> ItemBarra in
                var i = i
                i.daSeta = i.quadro.minX - seta.minX
                return i
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                defer { self.fotografando = false }
                let mesmos = lista.count == antigos.count && zip(lista, antigos).allSatisfy { n, v in
                    n.mesmo(v) && abs(n.quadro.width - v.quadro.width) < 0.5 && abs(n.daSeta - v.daSeta) < 0.5
                        && telas.allSatisfy { v.fotos[$0.0] != nil }
                }
                if mesmos, Date().timeIntervalSince(self.fotosDe) < 1800 {
                    self.itens = zip(lista, antigos).map { n, v in
                        var i = n
                        i.fotos = v.fotos
                        return i
                    }
                } else {
                    // Os mesmos ícones em cada tela: mesma distância da borda direita, centrados na barra dela.
                    var fotos: [String: [(NSImage, CGRect)?]] = [:]
                    for (k, banda, dx) in telas {
                        let quadros = lista.map { $0.quadro.offsetBy(dx: dx, dy: banda.midY - bandaDaSeta.midY) }
                        fotos[k] = await Itens.fotografar(quadros, barra: banda)
                    }
                    self.fotosDe = Date()
                    self.itens = lista.enumerated().map { n, item in
                        var i = item
                        for (k, _, dx) in telas {
                            if let (img, q) = fotos[k]?[n] { i.fotos[k] = Foto(imagem: img, lugar: CGRect(x: q.minX - seta.minX - dx, y: 0, width: q.width, height: q.height)) }
                        }
                        return i
                    }
                    registrar("fotografou os ícones: " + self.itens.map { "\($0.nome) \($0.fotos.values.map(\.lugar.minX))" }.joined(separator: " | "))
                }
                guard self.rodada == r, !self.barra.escondido else { self.fechando = false; return }
                let chave = { (i: ItemBarra) in "\(i.pid) \(i.ordem) \(i.descricao)" }
                let mudouOrdem = !antigos.isEmpty && lista.map(chave) != antigos.map(chave)
                if mudouOrdem { registrar("ícones mudaram de ordem: procura o lugar dos espaçadores") }
                self.fecharComPalco(r, refazer: mudouOrdem)
            }
        }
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
        guard barra.escondido, prefs.bool(forKey: "passarMouse"), emCimaDaSeta() else { passagem?.invalidate(); passagem = nil; return }
        guard passagem == nil else { return }
        passagem = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.passagem = nil
            guard self.barra.escondido, self.emCimaDaSeta() else { return }
            self.abriuPassando = Date()
            self.abrirBarra()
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
        if !Itens.podeLer {
            m.addItem(item(texto("Liberar Acessibilidade para os ícones aparecerem no lugar…", "Allow Accessibility so icons appear in place…"), #selector(liberarLeitura), false))
        } else if !Itens.podeFotografar {
            m.addItem(item(texto("Liberar Gravação de Tela para os ícones aparecerem no lugar…", "Allow Screen Recording so icons appear in place…"), #selector(liberarFoto), false))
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
