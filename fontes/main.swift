import AppKit
import ServiceManagement

// Só com CORTINA_LOG no ambiente, para testar.
func registrar(_ s: @autoclosure () -> String) {
    guard ProcessInfo.processInfo.environment["CORTINA_LOG"] != nil else { return }
    let hora = String(format: "%.2f", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 100))
    FileHandle.standardError.write((hora + " " + s() + "\n").data(using: .utf8)!)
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
    private var ronda: Timer?
    private var abriuPassando = Date.distantPast
    private var ultimoClique = Date.distantPast
    private var resgate = Date.distantPast
    private var versaoNova: String?
    private var consulta: Timer?
    private var sumida = false
    // Janelas transparentes sobre o vão, uma por trecho entre as pílulas (ver `tampar`).
    private var tampas: [NSPanel] = []
    private var ultimaTampa = ""
    private var mouseDeTeste: NSPoint?
    private var mouse: NSPoint { mouseDeTeste ?? NSEvent.mouseLocation }
    // Onde estão as pílulas (Atividades ao Vivo), em pontos com a origem no topo da tela principal. A acessibilidade
    // só é lida quando o MenuBarAgent avisa, na ronda e ao abrir ou fechar: a cada movimento do mouse seria demais.
    private var pilulasAgora: [CGRect] = []
    private let palco = Palco()
    // Só o fundo da barra fechada, sobre o vão enquanto um conserto procura lugar. Separado do `palco`: um clique
    // no meio do conserto abre a barra, e a abertura troca as fotos do `palco` sem pedir licença.
    private let cobertura = Palco()
    private var vigiaDoAgente: VigiaDoAgente?
    // Os ícones escondidos, com a foto e o lugar da última vez em que estiveram na barra, e a tela em que
    // foram lidos (a largura da pílula do Espelhamento muda 2 pt de uma tela para a outra).
    private var itens: [ItemBarra] = []
    private var telaDosItens = ""
    // A tela em uso quando as fotos foram tiradas: só nela os ícones saem acesos, nas outras saem apagados.
    private var telaDasFotos = ""
    // A barra fechada de cada tela, pelo quadro da tela: o fundo por onde os ícones passam.
    private struct Vazia {
        let foto: CGImage
        let banda: NSRect
        let muro: CGFloat
        let papel: URL?
        let quando: Date
        // As pílulas como estavam na foto, e a foto sem elas (o fundo da barra ao lado no lugar): ao abrir e fechar,
        // elas andam sozinhas no Palco. Vazio se a foto não serviu para isso.
        var pilulas: [Pilula] = []
        var limpa: CGImage? = nil
        // As larguras das pílulas que a barra tinha na foto, tenha dado para recortá-las ou não.
        var larguras: [CGFloat] = []
    }
    private var vazias: [String: Vazia] = [:]
    private var fotosDe = Date.distantPast
    // Acessibilidade acha os ícones; Gravação de Tela os fotografa. Sem as duas, eles entram deslizando.
    private var anima: Bool { Itens.podeLer && Itens.podeFotografar }
    private lazy var guarda = AutoCollapsePopupGuard(menuBarItemOwners: {
        Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .accessory }.compactMap(\.bundleIdentifier))
    }, log: { _ in })

    // MARK: Estado
    //
    // Parada: fechada ou aberta. No meio: abrindo (o fundo da barra por cima e os ícones crescendo) e fechando
    // (lendo os ícones, os espaçadores achando o lugar, os ícones encolhendo). Cada passo do meio tem prazo:
    // se algo não responder, a Cortina volta para um estado parado em vez de ficar presa.
    private enum Fase { case fechada, abrindo, aberta, fechando }
    private var fase: Fase = .aberta {
        didSet {
            desde = Date()
            registrar("fase \(fase)")
            guard fase == .abrindo || fase == .fechando else { return }
            let r = rodada, f = fase
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
                guard let self, self.rodada == r, self.fase == f else { return }
                registrar("prazo de \(f) esgotado: volta a um estado parado")
                self.palco.tirar(devagar: false)
                // Espaçadores ainda procurando o lugar: desistem, e a barra fica aberta.
                if self.barra.ocupada { self.barra.mostrar() }
                self.rodada += 1
                self.chegou(self.barra.escondido ? .fechada : .aberta, self.rodada)
            }
        }
    }
    private var desde = Date()
    // Cada abrir ou fechar ganha um número; o que ainda estava esperando de um anterior desiste.
    private var rodada = 0
    // Clique para abrir de novo no meio de um fechar: vale quando ele acabar.
    private var pedido = false

    func applicationDidFinishLaunching(_ n: Notification) {
        // Duas Cortinas ao mesmo tempo dão duas bolinhas e duas fotos brigando pela barra. A mais nova fica:
        // ao reinstalar, a antiga pode ainda estar fechando.
        let id = Bundle.main.bundleIdentifier ?? "local.cortina"
        for outra in NSRunningApplication.runningApplications(withBundleIdentifier: id) where outra != .current {
            registrar("fecha a outra Cortina, \(outra.processIdentifier)")
            outra.terminate()
        }
        prefs.register(defaults: ["segundos": 10, "passarMouse": true, "avisarVersao": true])
        // A faixa embaixo da barra (1.1 e 1.2) saiu.
        prefs.removeObject(forKey: "faixa")
        barra = Barra()
        barra.aoMudar = { [weak self] in self?.mudou() }
        barra.cobrir = { [weak self] ligar in self?.cobrirVao(ligar) }
        ligarSetinha()
        NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in self?.mouseAndou() }
        // O clique pode ter trocado a tela ativa, e o vão muda com ela.
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] e in
            self?.talvezEngolido(e)
            // Arrastar um ícone com ⌘ refaz a ordem só de quem está à mostra: a setinha se assenta no próximo fechar.
            if e.modifierFlags.contains(.command), self?.telaDaBarra() != nil { self?.barra.precisaAssentar = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self?.tampar() }
        }
        if !Itens.podeLer { Itens.pedirLeitura() }
        if !Itens.podeFotografar { Itens.pedirFoto() }
        // Com a barra fechada, um ícone novo pode cair entre a setinha e os espaçadores: confere quando um
        // app abre ou fecha, o Mac acorda, um monitor entra ou sai, e quando o MenuBarAgent mexe na janela dele
        // (é o que ele faz ao entrar um ícone). O timer de 10 s fica de reserva.
        let centro = NSWorkspace.shared.notificationCenter
        for nome in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didWakeNotification] {
            // O ícone de um app que abre aparece alguns instantes depois dele.
            centro.addObserver(forName: nome, object: nil, queue: .main) { [weak self] _ in
                for s in [0.5, 1.0, 2.0, 3.5] { DispatchQueue.main.asyncAfter(deadline: .now() + s) { self?.vigiar() } }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.vigiar() }
        }
        vigiaDoAgente = VigiaDoAgente { [weak self] in
            self?.vigiar()
            self?.atualizarPilulas()
        }
        ronda = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            self?.vigiaDoAgente?.conferir()
            self?.vigiar()
            self?.atualizarPilulas()
        }
        vigiaDoAgente?.conferir()
        atualizarPilulas()
        ouvirTeste()
        // Versão nova no GitHub: meio minuto depois de abrir e uma vez por dia.
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in self?.procurarVersao() }
        consulta = Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { [weak self] _ in self?.procurarVersao() }
        // O macOS leva um instante para colocar os itens na barra. Antes de esconder, a foto deles.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.fechar() }
    }

    private func ligarSetinha() {
        let botao = barra.seta.button!
        botao.target = self
        botao.action = #selector(clicou)
        botao.sendAction(on: [.leftMouseUp, .rightMouseUp])
        desenhar()
    }

    // Só para teste, e só com CORTINA_LOG: abrir e fechar sem o mouse, pelo mesmo caminho do clique. A barra é a de
    // uso diário, e clique de teste nela atrapalha quem está usando. `testes/alterna.sh abrir|fechar`.
    private func ouvirTeste() {
        guard ProcessInfo.processInfo.environment["CORTINA_LOG"] != nil else { return }
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("local.cortina.teste"), object: nil, queue: .main) { [weak self] n in
            guard let self else { return }
            registrar("teste: \(n.object as? String ?? "?") (fase \(self.fase))")
            switch n.object as? String {
            case "abrir": if self.fase == .fechada { self.abrir() }
            case "fechar": if self.fase == .aberta { self.barra.liberar(); self.fechar() }
            // tampa:X finge o mouse parado em X (x global) na barra da tela principal, por 1,2 s: mostra a tampa
            // de verdade, e o registro diz os trechos. O mouse de verdade não se mexe.
            case let o? where o.hasPrefix("tampa:"):
                guard let x = Double(o.dropFirst(6)), let t = NSScreen.screens.first else { break }
                self.mouseDeTeste = NSPoint(x: x, y: t.frame.maxY - 5)
                self.tampar()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.mouseDeTeste = nil; self.tampar() }
            // menus:X finge que os menus do app da frente acabam em X; menus:0 volta ao de verdade.
            case let o? where o.hasPrefix("menus:"):
                self.menusDeTeste = Double(o.dropFirst(6)).flatMap { $0 > 0 ? CGFloat($0) : nil }
            default: break
            }
        }
    }

    // As pílulas só aparecem na barra da tela principal (medido com um monitor externo à esquerda: a barra dele não
    // tem nenhuma). A janela do MenuBarAgent da outra tela lista pílulas que não estão desenhadas, cópias atrasadas
    // uns 1,5 s e em lugares sem sentido: contá-las pintaria retalhos de barra andando por cima da outra tela.
    private func ehDasPilulas(_ t: NSScreen) -> Bool { t == NSScreen.screens.first }

    private func pilulas(em t: NSScreen) -> [CGRect] {
        guard ehDasPilulas(t) else { return [] }
        return pilulasAgora.filter { $0.midX >= t.frame.minX && $0.midX < t.frame.maxX }
    }

    private func atualizarPilulas() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let p = Itens.pilulas()
            DispatchQueue.main.async {
                guard let self else { return }
                if p != self.pilulasAgora {
                    self.pilulasAgora = p
                    self.tampar()
                }
                self.conferirFundoDasPilulas()
            }
        }
    }

    // O fundo guardado mostra as pílulas de quando foi tirado. Se apareceu ou saiu uma (o player toca ou para),
    // ele não serve para elas andarem, e uma foto nova, com a barra fechada e parada, é o único jeito. Só depois de
    // duas leituras seguidas diferentes e no máximo uma vez por minuto: a acessibilidade falha às vezes, e cada
    // foto acende o aviso de gravação, que empurra a barra uns 3,5 pt.
    private var leiturasDiferentes = 0
    private var ultimaRefoto = Date.distantPast
    private func conferirFundoDasPilulas() {
        guard anima, fase == .fechada, !barra.ocupada else { leiturasDiferentes = 0; return }
        guard let t = NSScreen.screens.first(where: ehDasPilulas), let v = vazias[chave(t)] else { return }
        let aqui = pilulas(em: t)
        guard aqui.count != v.larguras.count || !zip(aqui, v.larguras).allSatisfy({ abs($0.width - $1) < 3 }) else { leiturasDiferentes = 0; return }
        leiturasDiferentes += 1
        guard leiturasDiferentes >= 2, Date().timeIntervalSince(ultimaRefoto) > 60 else { return }
        leiturasDiferentes = 0
        ultimaRefoto = Date()
        registrar("pílulas mudaram (\(v.larguras.count) -> \(aqui.count)): fundo novo")
        vazias[chave(t)] = nil
        Task { @MainActor in await self.guardarFundo() }
    }

    private func vigiar() {
        guard fase == .fechada else { return }
        barra.vigiar()
    }

    // O ícone que caiu no vão fica à mostra até o conserto achar lugar para os espaçadores (0,4 a 0,7 s, com
    // a setinha e o vizinho mexendo). Cobre o trecho com o fundo já guardado, sem foto nova: cada foto acende o
    // aviso de gravação e empurra os ícones 3,5 pt. Tela sem fundo que sirva fica sem cobertura.
    private func cobrirVao(_ ligar: Bool) {
        guard ligar else { return cobertura.tirar(devagar: false) }
        guard anima, let partes = trechos(), let cenas = cenas(partes, muros: muros(), lista: [], parcial: true), !cenas.isEmpty else { return }
        cobertura.mostrar(cenas, entrando: false)
    }

    // Chegou a um estado parado: o fechar sozinho só conta com ela aberta, e o clique do meio do caminho vale agora.
    private func chegou(_ f: Fase, _ r: Int) {
        guard rodada == r else { return }
        // O clique do meio do caminho pedia o contrário de aonde ela ia. Se parou do outro lado (fechar sem
        // lugar para os espaçadores), o pedido já está atendido.
        let ia: Fase? = fase == .abrindo ? .aberta : fase == .fechando ? .fechada : nil
        let trocar = pedido && ia == f
        pedido = false
        fase = f
        relogio?.invalidate()
        if f == .aberta {
            guarda.reset()
            armar(TimeInterval(prefs.integer(forKey: "segundos")))
        }
        desenhar()
        tampar()
        // As pílulas acabaram de andar (ou de parar de andar): o quadro delas é outro.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.atualizarPilulas() }
        if trocar { f == .aberta ? fechar() : abrir() }
    }

    // A barra mudou por conta própria (a vigia não achou lugar, ou a setinha foi empurrada): o estado acompanha.
    private func mudou() {
        desenhar()
        tampar()
        if fase == .fechada, !barra.escondido {
            rodada += 1
            chegou(.aberta, rodada)
        } else if fase == .aberta, barra.escondido {
            rodada += 1
            chegou(.fechada, rodada)
        }
    }

    // MARK: Setinha

    @objc private func clicou() {
        ultimoClique = Date()
        let e = NSApp.currentEvent
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true { return abrirMenu() }
        // O mesmo clique, chegando atrasado depois de já valer pelo monitor global.
        guard Date().timeIntervalSince(resgate) > 0.7 else { return }
        tratarClique()
    }

    // Às vezes, depois de um clique no meio da abertura, o macOS 27 deixa a setinha com o fundo cinza de
    // "apertada", e o clique seguinte não chega ao app: o macOS só apaga o cinza. O app não consegue apagá-lo
    // (`highlight(false)` não muda nada), mas esse clique ainda passa pelo monitor global. Se, logo depois
    // de soltar o botão em cima da setinha, nenhum clique chegou pelo caminho normal, vale este.
    // Com o mouse encostado no topo da tela, o y do clique é igual ao topo da setinha: `contains` deixa a
    // borda de cima de fora, `NSMouseInRect` a inclui.
    private func talvezEngolido(_ e: NSEvent) {
        guard e.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
              let quadro = barra.seta.button?.window?.frame, NSMouseInRect(e.locationInWindow, quadro, false) else { return }
        let solto = Date()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, self.ultimoClique < solto.addingTimeInterval(-0.5) else { return }
            registrar("clique engolido pelo macOS")
            self.ultimoClique = Date()
            self.resgate = Date()
            self.tratarClique()
        }
    }

    private func tratarClique() {
        // Passar o mouse acabou de abrir: este clique queria abrir, não fechar.
        let acabouDeAbrir = Date().timeIntervalSince(abriuPassando) < 0.7
        registrar("clicou: \(fase)")
        switch fase {
        case .fechada:
            abrir()
        case .aberta:
            guard !acabouDeAbrir else { return }
            barra.liberar()
            fechar()
        // No meio do caminho, o clique vale pelo que se vê. Abrindo, os ícones já estão à vista: fecha já, sem
        // esperar a abertura acabar. Antes, o fechar esperava até 1,2 s, quem não via resposta clicava de novo,
        // e o segundo clique anulava o primeiro. Dentro do tempo de clique duplo do Mac, é o mesmo gesto.
        case .abrindo:
            guard !acabouDeAbrir, Date().timeIntervalSince(desde) > max(0.4, NSEvent.doubleClickInterval) else { return }
            // Fechar agora, ainda dentro do clique, cria os espaçadores e troca as fotos enquanto o macOS solta a
            // setinha, e às vezes ela fica com o fundo cinza de "apertada". Um instante depois, o clique já acabou.
            let r = rodada
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                guard let self, self.rodada == r else { return }
                if self.fase == .abrindo { self.fecharNoMeio() }
                // A abertura acabou nesse instante: o clique ainda queria fechar.
                else if self.fase == .aberta { self.barra.liberar(); self.fechar() }
            }
        // Fechando (cerca de 1 s), o clique é o mesmo pedido repetido por quem ainda não viu a barra fechar: virava
        // "abre de novo", e ela fechava e reabria sozinha. Só se o fechar demorar (procurando lugar), vale como abrir.
        case .fechando:
            if Date().timeIntervalSince(desde) > 1.5 { pedido = true }
        }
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
        // Um app ocupado não responde a tempo: vale o que ele disse da última vez.
        let app = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        let lido = menusDeTeste ?? Itens.fimDosMenus()
        if let lido { fimDosMenusDe[app] = lido }
        let fim = lido ?? fimDosMenusDe[app]
        let tela = fim.flatMap { x in NSScreen.screens.first { $0.frame.minX <= x && x < $0.frame.maxX } }
        let recuo = fim.map { $0 - (tela?.frame.minX ?? 0) } ?? 0
        return Dictionary(uniqueKeysWithValues: NSScreen.screens.map { (chave($0), $0.frame.minX + recuo) })
    }

    private var fimDosMenusDe: [pid_t: CGFloat] = [:]
    private var menusDeTeste: CGFloat?

    private func papel(_ t: NSScreen) -> URL? { NSWorkspace.shared.desktopImageURL(for: t) }

    // A barra guardada serve se a tela e o fundo de tela são os mesmos, se os menus de quando ela foi
    // fotografada acabavam antes dos de agora, e se tem menos de uma hora. A setinha pode ter andado: o
    // aviso de gravação empurra a barra uns 3,5 pt por alguns segundos depois de cada foto, e arrastar a
    // setinha com ⌘ a leva um ícone para lá ou para cá. O fundo é o mesmo: se a foto não chega até a
    // setinha, ela é esticada um pouco, o que no fundo desfocado da barra não aparece.
    // `menusCurtos`: serve também se os menus de agora acabam antes. Ao fechar não dá para tirar outra foto, e sem
    // cobertura nenhuma a barra inteira pulava à vista (21/12); o trecho onde a foto tem menus fica descoberto.
    private func vaziaQueServe(_ t: NSScreen, banda: NSRect, muro: CGFloat, menusCurtos: Bool = false) -> Vazia? {
        guard let v = vazias[chave(t)], v.banda.minX == banda.minX, v.banda.minY == banda.minY, v.banda.height == banda.height,
              v.banda.maxX >= banda.maxX - 60, menusCurtos || v.muro <= muro + 0.5, v.papel == papel(t),
              Date().timeIntervalSince(v.quando) < 3600 else { return nil }
        return v
    }

    private var comFoto: [ItemBarra] { itens.filter { !$0.fotos.isEmpty } }

    // A cena de cada tela: do fim dos menus até a setinha, o fundo guardado, e os ícones no lugar deles.
    // `parcial`: pula a tela sem fundo que sirva, em vez de desistir de todas.
    private func cenas(_ partes: [(tela: NSScreen, quadro: NSRect, setaX: CGFloat)], muros: [String: CGFloat], lista: [ItemBarra], parcial: Bool = false,
                       pilulas modo: Pilulas = .nao) -> [Palco.Cena]? {
        let ativa = barra.seta.button?.window?.screen.map(chave)
        var cenas: [Palco.Cena] = []
        for (t, banda, setaX) in partes {
            let curtos: Bool
            if case .fechando = modo { curtos = true } else { curtos = parcial }
            guard let v = vaziaQueServe(t, banda: banda, muro: muros[chave(t)] ?? banda.minX, menusCurtos: curtos) else { if parcial { continue }; return nil }
            let muro = max(muros[chave(t)] ?? banda.minX, v.muro)
            let inicio = max(banda.minX, muro - 4)
            let q = NSRect(x: inicio, y: banda.minY, width: setaX - inicio, height: banda.height)
            // As pílulas andam sozinhas, e o fundo vem sem elas.
            let pilulas = andamentoDasPilulas(modo, v, tela: t, setaX: setaX, quadro: q, lista: lista)
            let base = pilulas != nil ? v.limpa! : v.foto
            let escala = CGFloat(base.width) / v.banda.width
            let largura = min(q.width, v.banda.maxX - inicio)
            guard q.width > 0, largura > 0, let recorte = base.cropping(to: CGRect(x: (inicio - v.banda.minX) * escala, y: 0, width: largura * escala, height: CGFloat(v.foto.height))) else {
                if parcial { continue }
                return nil
            }
            // A setinha andou para a direita desde a foto (o aviso de gravação empurra a barra, um ícone à direita
            // saiu): a foto não chega até ela. Esticada até lá, o fundo de tela entortava (14/12); a sobra fica
            // com a última coluna da foto, e o resto continua no lugar.
            let fundo = largura < q.width ? Self.comBorda(recorte, largura: Int((q.width * escala).rounded())) ?? recorte : recorte
            var c = Palco.Cena(quadro: q, fundo: fundo)
            c.setaX = setaX
            c.pilulas = pilulas ?? []
            c.icones = lista.enumerated().compactMap { n, i in
                guard let f = foto(i, t, ativa: ativa) else { return nil }
                return (n, f.imagem, NSRect(x: setaX + f.lugar.minX - q.minX, y: (q.height - f.lugar.height) / 2, width: f.lugar.width, height: f.lugar.height))
            }
            cenas.append(c)
        }
        return cenas
    }

    // Ao abrir, a pílula está onde a foto a mostra e vai para a esquerda do ícone que ficou mais à esquerda. Ao fechar,
    // vai de onde está agora para onde a foto a mostra. Nil (fica a foto de antes, com a pílula pintada) se as de agora não
    // são as da foto: outra quantidade, outra largura, ou fora do lugar de fechada.
    private enum Pilulas { case nao, abrindo(agora: [CGRect]), fechando(agora: [CGRect]) }

    // O espaço que o macOS deixa entre a pílula e o ícone mais à esquerda. Muda com o ícone (15 pt no ChatGPT Dot,
    // 22 em outros), então vale o medido da última vez com aquele ícone na ponta.
    private func folgaDaPilula(_ i: ItemBarra) -> CGFloat {
        (prefs.dictionary(forKey: "folgasDaPilula")?[i.nome] as? Double).map { CGFloat($0) } ?? 20
    }

    private func medirFolgaDaPilula(_ lista: [ItemBarra], _ pilulas: [CGRect]) {
        guard let i = lista.first, let p = pilulas.last(where: { $0.maxX <= i.quadro.minX }) else { return }
        let f = Double(i.quadro.minX - p.maxX)
        guard f < 40, abs(f - Double(folgaDaPilula(i))) >= 0.5 else { return }
        var d = prefs.dictionary(forKey: "folgasDaPilula") ?? [:]
        d[i.nome] = f
        prefs.set(d, forKey: "folgasDaPilula")
        registrar("folga da pílula com \(i.nome): \(f)")
    }

    private func andamentoDasPilulas(_ modo: Pilulas, _ v: Vazia, tela t: NSScreen, setaX: CGFloat, quadro q: NSRect, lista: [ItemBarra]) -> [(CGImage, NSRect, NSRect)]? {
        guard !v.pilulas.isEmpty, v.limpa != nil else { return nil }
        let agora: [CGRect]
        switch modo {
        case .nao: return nil
        case .abrindo(let a), .fechando(let a): agora = a
        }
        guard ehDasPilulas(t) else { return nil }
        let aqui = agora.filter { $0.midX >= t.frame.minX && $0.midX < t.frame.maxX }
        let fechadas = v.pilulas.map { setaX + $0.daSeta }
        guard aqui.count == v.pilulas.count, let primeira = fechadas.first, primeira >= q.minX + 4,
              zip(aqui, v.pilulas).allSatisfy({ abs($0.width - $1.tamanho.width) < 3 }) else { return nil }
        func quadro(_ x: CGFloat, _ p: Pilula) -> NSRect {
            NSRect(x: x - q.minX, y: q.height - p.abaixoDoTopo - p.tamanho.height, width: p.tamanho.width, height: p.tamanho.height)
        }
        switch modo {
        case .abrindo:
            guard zip(aqui, fechadas).allSatisfy({ abs($0.minX - $1) < 3 }), let ponta = lista.min(by: { $0.daSeta < $1.daSeta }),
                  let ultima = v.pilulas.last else { return nil }
            let dx = (setaX + ponta.daSeta - folgaDaPilula(ponta)) - (fechadas[fechadas.count - 1] + ultima.tamanho.width)
            guard dx < 0, primeira + dx >= q.minX else { return nil }
            registrar("pílulas abrindo: \(fechadas.map { Int($0) }) andam \(Int(dx)) pt")
            return zip(v.pilulas, fechadas).map { p, x in (p.imagem, quadro(x, p), quadro(x + dx, p)) }
        default:
            registrar("pílulas fechando: de \(aqui.map { Int($0.minX) }) para \(fechadas.map { Int($0) })")
            return zip(v.pilulas, zip(aqui, fechadas)).map { p, par in (p.imagem, quadro(par.0.minX, p), quadro(par.1, p)) }
        }
    }

    private static func comBorda(_ img: CGImage, largura w: Int) -> CGImage? {
        guard w > img.width, let borda = img.cropping(to: CGRect(x: img.width - 1, y: 0, width: 1, height: img.height)),
              let ctx = CGContext(data: nil, width: w, height: img.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: img.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let h = CGFloat(img.height)
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: CGFloat(img.width), height: h))
        ctx.draw(borda, in: CGRect(x: CGFloat(img.width), y: 0, width: CGFloat(w - img.width), height: h))
        return ctx.makeImage()
    }

    // A foto de um ícone para a tela `t`. Se a tela em uso mudou desde a foto, a acesa vai para a que está
    // em uso agora, e a que estava em uso fica com uma apagada: senão, os ícones acendem ou apagam de uma
    // vez quando a foto sai.
    private func foto(_ i: ItemBarra, _ t: NSScreen, ativa: String?) -> Foto? {
        let k = chave(t)
        if k == ativa, let f = i.fotos[telaDasFotos] { return f }
        if k != ativa, k == telaDasFotos, let f = i.fotos.first(where: { $0.key != telaDasFotos })?.value { return f }
        return i.fotos[k] ?? i.fotos.values.first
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

    // Fotografa o fundo das telas que ainda não têm um que sirva. Só com a barra fechada e parada:
    // no meio de um fechar, a foto sairia com ícones dentro e eles apareceriam em dobro por uma hora.
    private func guardarFundo() async {
        // Com os espaçadores mexendo (conserto ou refazer), há ícone à mostra: a foto sairia com ele.
        guard anima, barra.escondido, !barra.ocupada, let partes = trechos() else { return }
        let muro = muros()
        let faltam = partes.filter { vaziaQueServe($0.tela, banda: $0.quadro, muro: muro[chave($0.tela)] ?? $0.quadro.minX) == nil }
        guard !faltam.isEmpty else { return }
        registrar("fotografa a barra: " + faltam.map { p in
            guard let v = vazias[chave(p.tela)] else { return "\(p.quadro.minX) sem foto" }
            return "\(p.quadro.minX) muro \(v.muro) agora \(muro[chave(p.tela)] ?? 0), idade \(Int(Date().timeIntervalSince(v.quando))) s"
        }.joined(separator: " | "))
        // As pílulas como estão antes da foto: ela acende o aviso de gravação, que empurra a barra uns 3,5 pt depois.
        let pilulas = await Itens.pilulasSemTravar()
        let fotos = await fotosDasBarras(faltam)
        guard barra.escondido, !barra.ocupada else { return }
        for p in faltam {
            guard let f = fotos[chave(p.tela)] else { continue }
            var v = Vazia(foto: f, banda: p.quadro, muro: muro[chave(p.tela)] ?? p.quadro.minX, papel: papel(p.tela), quando: Date())
            let daTela = ehDasPilulas(p.tela) ? pilulas.filter { $0.midX >= p.tela.frame.minX && $0.midX < p.tela.frame.maxX } : []
            v.larguras = daTela.map(\.width)
            if !daTela.isEmpty, let (limpa, recortes) = Itens.tirarPilulas(de: f, faixa: paraCima(p.quadro), pilulas: daTela, seta: p.setaX) {
                v.limpa = limpa
                v.pilulas = recortes
            }
            registrar("fundo guardado em \(p.quadro.minX): \(v.pilulas.count) pílulas de \(pilulas.map { "\(Int($0.minX))+\(Int($0.width))" })")
            vazias[chave(p.tela)] = v
        }
    }

    // Quanto tempo o macOS leva para os ícones pararem por baixo da foto (medido no 27.2.1, com folga):
    // ao abrir, desde que os espaçadores encolhem; ao fechar, desde que eles alargam.
    private static let tempoAbrindo: TimeInterval = 1.0
    private static let tempoFechando: TimeInterval = 0.7

    private func depois(_ s: TimeInterval, rodada r: Int, _ feito: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + s) { [weak self] in if self?.rodada == r { feito() } }
    }

    // Abre com o fundo da barra por cima, onde os ícones crescem no lugar; por baixo, o macOS os traz deslizando.
    private func abrir() {
        guard fase == .fechada else { return }
        rodada += 1
        let r = rodada, lista = comFoto
        pedido = false
        fase = .abrindo
        guard anima, !lista.isEmpty, trechos() != nil else {
            barra.mostrar()
            return chegou(.aberta, r)
        }
        Task { @MainActor in
            // O fundo normalmente já foi guardado ao fechar; falta se a tela, o fundo de tela ou o app da frente mudou.
            await guardarFundo()
            guard rodada == r, fase == .abrindo else { return }
            let pilulas = await Itens.pilulasSemTravar()
            guard rodada == r, fase == .abrindo else { return }
            // Medido depois da foto: o aviso de gravação pode ter empurrado a setinha.
            guard let partes = trechos(), let cenas = cenas(partes, muros: muros(), lista: lista, pilulas: .abrindo(agora: pilulas)) else {
                barra.mostrar()
                return chegou(.aberta, r)
            }
            palco.mostrar(cenas, entrando: true)
            barra.mostrar()
            // Antes disso, a acessibilidade diz onde as pílulas estão no balanço do macOS (vão ~20 pt além e voltam em
            // 0,6 s), não onde vão parar.
            // Diferença grande é ícone que entrou ou saiu: aí elas andam junto com os outros, em `conferirAoAbrir`.
            depois(0.7, rodada: r) { [weak self] in self?.acertarPilulas(r, ate: 12) }
            depois(Self.tempoAbrindo, rodada: r) { [weak self] in self?.conferirAoAbrir(r, lista: lista) }
        }
    }

    private func acertarPilulas(_ r: Int, ate limite: CGFloat = .infinity) {
        Task { @MainActor in
            let p = await Itens.pilulasSemTravar()
            guard rodada == r, fase == .abrindo, let t = NSScreen.screens.first(where: ehDasPilulas) else { return }
            palco.acertarPilulas(p.filter { $0.midX >= t.frame.minX && $0.midX < t.frame.maxX }.map(\.minX), ate: limite)
        }
    }

    // Os ícones guardados são de quando a barra fechou. Se um app abriu ou fechou depois, os de verdade não
    // batem com a foto: antes de tirá-la, ela se ajeita até ficar igual à barra.
    private func conferirAoAbrir(_ r: Int, lista: [ItemBarra]) {
        let pronto = { [weak self] in
            self?.palco.tirar()
            self?.chegou(.aberta, r)
        }
        guard let j = barra.seta.button?.window, let tela = j.screen else { return pronto() }
        let seta = paraCima(j.frame), telaCG = paraCima(tela.frame)
        // Lidos em outra tela, os lugares mudam uns pontos (a pílula do Espelhamento anda 3,5 pt): abaixo disso
        // não é ícone que andou, e a foto deslizaria à toa.
        let folga: CGFloat = chave(tela) == telaDosItens ? 0.5 : 4
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let agora = Itens.escondidos(seta: seta, tela: telaCG)
            DispatchQueue.main.async {
                guard let self, self.rodada == r else { return }
                // Lista vazia é a acessibilidade que falhou, não a barra que esvaziou.
                guard !agora.isEmpty else { return pronto() }
                var desvio: [Int: CGFloat] = [:]
                var usados = Set<Int>()
                for (n, v) in lista.enumerated() {
                    // A largura muda 1 ou 2 pt de uma tela para a outra (a pílula do Espelhamento): só conta como outro ícone se mudar muito.
                    guard let k = agora.indices.first(where: { !usados.contains($0) && agora[$0].mesmo(v) }), abs(agora[k].quadro.width - v.quadro.width) < 4 else { continue }
                    let dx = agora[k].quadro.minX - seta.minX - v.daSeta
                    desvio[n] = abs(dx) < folga ? 0 : dx
                    usados.insert(k)
                }
                let novos = agora.indices.filter { !usados.contains($0) }.map { (x: agora[$0].quadro.minX - seta.minX, largura: agora[$0].quadro.width) }
                guard desvio.count < lista.count || !novos.isEmpty || desvio.values.contains(where: { abs($0) >= 0.5 }) else { return pronto() }
                registrar("ícones mudaram ao abrir: \(novos.count) novos, \(lista.count - desvio.count) saíram, \(desvio.values.filter { abs($0) >= 0.5 }.count) andaram")
                self.acertarPilulas(r)
                self.palco.rearrumar(desvio: desvio, novos: novos)
                self.depois(Palco.tempoRearrumando, rodada: r, pronto)
            }
        }
    }

    // Clique com a barra ainda abrindo: os ícones já apareceram, então fecha agora, com as fotos que já estão
    // em mãos (nada mudou desde que abriu). A conferência da abertura, ainda por vir, desiste pela rodada.
    private func fecharNoMeio() {
        rodada += 1
        let r = rodada
        pedido = false
        fase = .fechando
        relogio?.invalidate()
        // A barra nem começou a abrir (ainda fotografando o fundo): volta como estava.
        guard !barra.escondido else {
            palco.tirar(devagar: false)
            return chegou(.fechada, r)
        }
        // As pílulas de agora: o macOS já pôs o lugar final delas, mesmo com os ícones ainda deslizando.
        Task { @MainActor in
            let pilulas = await Itens.pilulasSemTravar()
            guard rodada == r, fase == .fechando else { return }
            fecharComPalco(r, pilulas: pilulas)
        }
    }

    // Fecha com o fundo da barra por cima e os ícones nele, que encolhem e somem no lugar enquanto o macOS os
    // leva embora por baixo. Antes, vê quais ícones vão sumir e, se mudaram, fotografa-os enquanto estão na barra.
    private func fechar() {
        guard fase == .aberta else { return }
        rodada += 1
        let r = rodada
        pedido = false
        fase = .fechando
        relogio?.invalidate()
        palco.tirar(devagar: false)
        guard Itens.podeLer, let j = barra.seta.button?.window, let tela = j.screen else {
            return barra.esconder { [weak self] ok in self?.fechou(ok, r) }
        }
        let seta = paraCima(j.frame), telaCG = paraCima(tela.frame), telaAgora = chave(tela)
        if barra.precisaAssentar {
            return DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let direita = Itens.larguraDaDireita(seta: seta, tela: telaCG)
                DispatchQueue.main.async {
                    guard let self, self.rodada == r, self.fase == .fechando else { return }
                    self.barra.assentar(direita: direita, trocou: { self.ligarSetinha() }) {
                        guard self.rodada == r, self.fase == .fechando else { return }
                        self.barra.precisaAssentar = false
                        // Os ícones ainda balançam pela troca: fotografados agora, sairiam fora do lugar.
                        self.depois(0.9, rodada: r) {
                            self.fase = .aberta
                            self.fechar()
                        }
                    }
                }
            }
        }
        let bandaDaSeta = CGRect(x: telaCG.minX, y: telaCG.minY, width: telaCG.width, height: alturaDaBarra(tela))
        // A barra de cada tela, e quanto a setinha dela está deslocada da desta.
        let telas = NSScreen.screens.map { t -> (String, CGRect, CGFloat) in
            let b = paraCima(NSRect(x: t.frame.minX, y: t.frame.maxY - alturaDaBarra(t), width: t.frame.width, height: alturaDaBarra(t)))
            return (chave(t), b, t.frame.maxX - tela.frame.maxX)
        }
        // A barra fechada de cada tela, se ainda é a de agora: o fundo atrás de cada ícone, para recortá-lo.
        let atras = Dictionary(uniqueKeysWithValues: NSScreen.screens.compactMap { t -> (String, (foto: CGImage, faixa: CGRect, muro: CGFloat))? in
            guard let v = vazias[chave(t)], v.papel == papel(t), Date().timeIntervalSince(v.quando) < 3600 else { return nil }
            // Sem as pílulas: um ícone que para onde havia uma saía com buracos pretos (21/12).
            return (chave(t), (v.limpa ?? v.foto, paraCima(v.banda), v.muro))
        })
        let antigos = itens
        // Lidos na mesma tela, os quadros batem até o meio ponto; em outra, a pílula do Espelhamento muda 2 pt
        // de largura e anda 3,5 pt.
        let folga: CGFloat = telaAgora == telaDosItens ? 0.5 : 4
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let lista = Itens.escondidos(seta: seta, tela: telaCG).map { i -> ItemBarra in
                var i = i
                i.daSeta = i.quadro.minX - seta.minX
                return i
            }
            let pilulas = Itens.pilulas()
            Task { @MainActor [weak self] in
                guard let self, self.rodada == r, self.fase == .fechando else { return }
                self.medirFolgaDaPilula(lista, pilulas)
                let mesmos = lista.count == antigos.count && zip(lista, antigos).allSatisfy { n, v in
                    n.mesmo(v) && abs(n.quadro.width - v.quadro.width) < folga && abs(n.daSeta - v.daSeta) < folga
                        && telas.allSatisfy { v.fotos[$0.0] != nil && (v.fotos[$0.0]!.limpa || atras[$0.0] == nil) }
                }
                if mesmos, Date().timeIntervalSince(self.fotosDe) < 1800 {
                    self.itens = zip(lista, antigos).map { n, v in
                        var i = n
                        i.fotos = v.fotos
                        return i
                    }
                } else {
                    // Os mesmos ícones em cada tela: mesma distância da borda direita, centrados na barra dela.
                    var fotos: [String: [(NSImage, CGRect, Bool)?]] = [:]
                    for (k, banda, dx) in telas {
                        let quadros = lista.map { $0.quadro.offsetBy(dx: dx, dy: banda.midY - bandaDaSeta.midY) }
                        fotos[k] = await Itens.fotografar(quadros, barra: banda, atras: atras[k])
                    }
                    guard self.rodada == r, self.fase == .fechando else { return }
                    self.fotosDe = Date()
                    self.telaDasFotos = telaAgora
                    self.itens = lista.enumerated().map { n, item in
                        var i = item
                        for (k, _, dx) in telas {
                            if let (img, q, limpa) = fotos[k]?[n] { i.fotos[k] = Foto(imagem: img, lugar: CGRect(x: q.minX - seta.minX - dx, y: 0, width: q.width, height: q.height), limpa: limpa) }
                        }
                        return i
                    }
                    registrar("fotografou os ícones: " + self.itens.map { "\($0.nome) \($0.fotos.values.map { "\($0.lugar.minX)\($0.limpa ? "" : " sem fundo")" })" }.joined(separator: " | "))
                }
                self.telaDosItens = telaAgora
                self.fecharComPalco(r, pilulas: pilulas)
            }
        }
    }

    private func fecharComPalco(_ r: Int, pilulas: [CGRect]) {
        let lista = comFoto
        if anima, !lista.isEmpty, let partes = trechos(), let cenas = cenas(partes, muros: muros(), lista: lista, pilulas: .fechando(agora: pilulas)) {
            palco.mostrar(cenas, entrando: false)
        } else {
            registrar("fecha sem cobertura")
        }
        barra.esconder { [weak self] ok in
            guard let self, self.rodada == r else { return }
            // Os ícones começam a sair agora, por baixo da foto: ela fica até eles pararem.
            self.depois(ok && self.palco.ativo ? Self.tempoFechando : 0, rodada: r) {
                self.palco.tirar()
                self.fechou(ok, r)
            }
        }
    }

    private func fechou(_ ok: Bool, _ r: Int) {
        guard rodada == r else { return }
        if !ok { registrar("não fechou") }
        chegou(ok ? .fechada : .aberta, r)
        guard ok else { return }
        // O fundo para o próximo abrir, se faltar: com a barra parada, depois de a foto de cima sair.
        depois(0.6, rodada: r) { [weak self] in
            guard let self, self.fase == .fechada, !self.barra.ocupada else { return }
            Task { @MainActor in await self.guardarFundo() }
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

    // MARK: Fechar sozinha

    private func armar(_ s: TimeInterval) {
        relogio?.invalidate()
        guard s > 0 else { return }
        relogio = Timer.scheduledTimer(withTimeInterval: s, repeats: false) { [weak self] _ in
            guard let self, self.fase == .aberta else { return }
            if self.telaDaBarra() != nil || NSEvent.pressedMouseButtons != 0 || self.guarda.defersCollapse() { self.armar(1.5) }
            // A última busca não achou lugar para os espaçadores: espera ela poder tentar de novo.
            else if self.barra.emPausa { self.armar(5) }
            else { self.fechar() }
        }
    }

    // MARK: Passar o mouse

    // A tela em que o mouse está em cima da barra de menu, se estiver.
    private func telaDaBarra() -> NSScreen? {
        let p = mouse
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

    private func novaTampa() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .popUpMenu
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = false
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        return p
    }

    // O macOS acende o espaçador inteiro quando se clica nele. Com o mouse em cima do vão,
    // janelas transparentes recebem o clique no lugar dele. As pílulas ficam dentro do vão (o macOS as desenha à
    // esquerda de todos os ícones, por cima dos espaçadores) e precisam do clique: a tampa cobre só o que está
    // entre elas, antes da primeira e depois da última.
    private func tampar() {
        let x = mouse.x
        guard let tela = telaDaBarra(), let v = barra.vao(na: tela), x >= v.minX, x < v.maxX else {
            if ultimaTampa != "fora" { ultimaTampa = "fora"; registrar("tampa: fora") }
            return tampas.forEach { $0.orderOut(nil) }
        }
        let altura = max(v.height, alturaDaBarra(tela))
        var partes: [(de: CGFloat, ate: CGFloat)] = []
        var inicio = v.minX
        for p in pilulas(em: tela) where p.midX >= v.minX && p.midX < v.maxX {
            if p.minX > inicio { partes.append((inicio, p.minX)) }
            inicio = max(inicio, p.maxX)
        }
        if inicio < v.maxX { partes.append((inicio, v.maxX)) }
        while tampas.count < partes.count { tampas.append(novaTampa()) }
        for (i, t) in tampas.enumerated() {
            guard i < partes.count else { t.orderOut(nil); continue }
            t.setFrame(NSRect(x: partes[i].de, y: tela.frame.maxY - altura, width: partes[i].ate - partes[i].de, height: altura), display: false)
            t.orderFrontRegardless()
        }
        let quadros = partes.map { "\(Int($0.de))-\(Int($0.ate))" }.joined(separator: " ")
        if quadros != ultimaTampa { ultimaTampa = quadros; registrar("tampa: \(quadros)") }
    }

    private func mouseAndou() {
        if deveSumir != sumida { desenhar() }
        tampar()
        guard fase == .fechada, prefs.bool(forKey: "passarMouse"), emCimaDaSeta() else { passagem?.invalidate(); passagem = nil; return }
        guard passagem == nil else { return }
        passagem = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.passagem = nil
            guard self.fase == .fechada, self.emCimaDaSeta() else { return }
            self.abriuPassando = Date()
            self.abrir()
        }
    }

    // MARK: Menu do botão direito

    private func abrirMenu() {
        let m = NSMenu()
        m.delegate = self
        if let v = versaoNova {
            if Versao.atualizando {
                // Sem ação, o item fica apagado: mostra que o primeiro clique valeu.
                m.addItem(withTitle: texto("Atualizando para a versão \(v)…", "Updating to version \(v)…"), action: nil, keyEquivalent: "").isEnabled = false
            } else {
                m.addItem(item(texto("Atualizar para a versão \(v)…", "Update to version \(v)…"), #selector(atualizar), false))
            }
            m.addItem(.separator())
        }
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
        m.addItem(item(texto("Abrir com o Mac e manter aberta", "Open at login and keep running"), #selector(alternarInicio), Sempre.ligado))
        m.addItem(item(texto("Avisar de versão nova", "Check for updates"), #selector(alternarVersao), prefs.bool(forKey: "avisarVersao")))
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
        if fase == .aberta { armar(TimeInterval(i.tag)) }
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
            if Sempre.ligado { try Sempre.desligar() } else { try Sempre.ligar() }
        } catch {
            NSApp.activate()
            NSAlert(error: error).runModal()
        }
    }
}

extension Cortina {
    fileprivate func procurarVersao() {
        guard prefs.bool(forKey: "avisarVersao") else { return }
        Versao.consultar { [weak self] nova in
            registrar("versão mais nova no GitHub: \(nova ?? "nenhuma") (esta é a \(Versao.atual))")
            self?.versaoNova = nova
        }
    }

    @objc fileprivate func alternarVersao() {
        let liga = !prefs.bool(forKey: "avisarVersao")
        prefs.set(liga, forKey: "avisarVersao")
        if liga { procurarVersao() } else { versaoNova = nil }
    }

    // Sem o clone (baixada em .zip, ou pasta apagada), abre a página no GitHub.
    @objc fileprivate func atualizar() {
        guard let pasta = Versao.fonte else {
            NSWorkspace.shared.open(Versao.pagina)
            return
        }
        registrar("atualiza a partir de \(pasta.path)")
        do {
            try Versao.atualizar(pasta) { [weak self] fim in self?.avisarFalha(fim) }
        } catch {
            avisarFalha(error.localizedDescription)
        }
    }

    private func avisarFalha(_ fim: String) {
        NSApp.activate()
        let a = NSAlert()
        a.messageText = texto("Não deu para atualizar a Cortina", "Couldn't update Cortina")
        a.informativeText = fim + "\n\n" + texto("Registro completo em ~/Library/Logs/Cortina-atualizar.log.", "Full log in ~/Library/Logs/Cortina-atualizar.log.")
        a.addButton(withTitle: texto("Abrir no GitHub", "Open on GitHub"))
        a.addButton(withTitle: "OK")
        if a.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(Versao.pagina) }
    }
}

// Cortina --atualizar [pasta do clone]: o mesmo que o item do menu, pelo Terminal. Se der certo, o instalar.sh
// fecha também este processo.
if let i = CommandLine.arguments.firstIndex(of: "--atualizar") {
    let dada = CommandLine.arguments.dropFirst(i + 1).first.map { URL(fileURLWithPath: $0) }
    guard let pasta = dada ?? Versao.fonte else {
        print("Sem o clone de onde a Cortina foi instalada. Baixe de novo: \(Versao.pagina)")
        exit(1)
    }
    do {
        try Versao.atualizar(pasta) { fim in print(fim); exit(1) }
    } catch {
        print(error.localizedDescription)
        exit(1)
    }
    print("Atualizando a partir de \(pasta.path). Registro em \(Versao.registro.path)")
    RunLoop.main.run()
}

// Pelo Terminal: Cortina --abrir-com-mac. Liga o agente que abre a Cortina com o Mac e a mantém aberta.
if CommandLine.arguments.contains("--abrir-com-mac") {
    do { try Sempre.ligar() } catch { print(error.localizedDescription) }
    print(Sempre.ligado ? "ligado" : "desligado")
    exit(0)
}

// Aberta à mão (Finder, open, instalar.sh) com o agente ligado: quem cuida da Cortina é ele. Chama a dele e sai,
// para não ficar na barra uma Cortina que ninguém reabre se cair. Quem vem da 1.5.0 passa para o agente aqui.
if !Sempre.peloAgente {
    if SMAppService.mainApp.status == .enabled { try? Sempre.ligar() }
    if Sempre.ligado, Sempre.chamarAgente() { exit(0) }
}

let app = NSApplication.shared
let cortina = Cortina()
app.delegate = cortina
app.setActivationPolicy(.accessory)
app.run()
