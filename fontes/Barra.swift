import AppKit

// Esconde ícones empurrando-os para fora da barra com espaçadores à esquerda da setinha.
// Não usa o "modo prova" do macOS 27 (o que o Hidden Bar usa), que trava o relógio e as notificações.
//
// Como o macOS 27 ordena a barra (medido em 08/12/2026): cada item tem uma chave de ordem, e a maior fica
// mais à esquerda (o relógio é 0). Quem guarda as chaves é o MenuBarAgent, num arquivo que a Cortina não
// tem permissão de ler. `NSStatusItem Preferred Position <nome>`, nas preferências do app, só semeia a chave
// de um nome que o MenuBarAgent ainda não guardou, e arrastar com ⌘ troca as chaves guardadas (a da setinha,
// semeada com 167, virou 170). Por isso a Cortina não calcula onde um espaçador cai: ela cria, mede pela
// janela do item e, se errou, tenta outra semente com outro nome.
final class Barra {
    // Medido no macOS 27.2.1: um item que chega à metade da tela é descartado, e perto dela
    // o sistema mostra o botão «. Com esta folga, e ao menos dois espaçadores, o « não aparece.
    private static let folga: CGFloat = 60
    // Posição inicial da setinha, na primeira vez: à esquerda dos ícones do sistema.
    private static let posicaoInicial = 167.0

    private(set) var escondido = false
    // Mexendo nos espaçadores: a barra ainda não chegou aonde vai.
    private(set) var ocupada = false
    // Avisa a cada mudança de `escondido`.
    var aoMudar: (() -> Void)?
    // Um conserto está procurando lugar, com um ícone à mostra: quem desenha cobre o vão até ele acabar.
    var cobrir: ((Bool) -> Void)?
    private var coberto = false {
        didSet { if coberto != oldValue { cobrir?(coberto) } }
    }

    private(set) var seta: NSStatusItem
    private var espacadores: [NSStatusItem] = []
    // A caminho de sair da barra: encolhidos depois de abrir ou, num conserto, os largos que seguem escondendo
    // até o novo achar o lugar. Quem abre, refaz ou desiste no meio tira estes também.
    private var saindo: [NSStatusItem] = []
    // Muda a cada abrir ou fechar: uma espera de antes dele não vale mais.
    private var rodada = 0
    // Quem pediu para fechar e espera a resposta: fechou (true) ou ficou aberta (false).
    private var esperando: [(Bool) -> Void] = []
    // A busca não achou lugar: o fechar sozinho não tenta de novo antes disto, para não mexer na barra a cada 5 s.
    private var pausaAte = Date.distantPast
    var emPausa: Bool { Date() < pausaAte }
    // Quantas vezes seguidas a vigia não achou a setinha na barra.
    private var semSetinha = 0

    init() {
        Barra.definirPosicao(Barra.posicaoInicial, nome: Barra.nomeDaSetinha, sobrescrever: false)
        seta = NSStatusBar.system.statusItem(withLength: 26)
        seta.autosaveName = Barra.nomeDaSetinha
        // Até a 1.3, cada espaçador guardava a própria semente: a do primeiro vira a de todos.
        if UserDefaults.standard.object(forKey: "semente") == nil,
           let antiga = UserDefaults.standard.object(forKey: Barra.chave(Barra.nomeEspacador(0))) as? Double {
            Barra.semente = antiga
        }
        Barra.limparPreferencias()
    }

    // MARK: Abrir e fechar

    // Fecha e responde quando os espaçadores já estão largos (os ícones começam a sair) ou quando não deu.
    func esconder(_ pronto: @escaping (Bool) -> Void = { _ in }) {
        if escondido { return pronto(true) }
        esperando.append(pronto)
        guard !ocupada else { return }
        ocupada = true
        rodada += 1
        // Fechou de novo antes de eles saírem: continuam no lugar, só encolhidos.
        if saindo.count == quantos {
            espacadores = saindo
            saindo = []
        } else {
            tirarSaindo()
        }
        registrar("barra.esconder | \(retrato)")
        // Entram com largura 0 e só alargam depois de conferidos: largo no lugar errado, um espaçador
        // empurraria a setinha para fora da barra ou deixaria um ícone à mostra.
        completar()
        esperarLugar(espacadores) { [weak self] in self?.colar(tentados: []) }
    }

    // O pedido veio de um clique: tenta mesmo depois de uma busca que não achou lugar.
    func liberar() { pausaAte = .distantPast }

    func mostrar() {
        // Ainda fechando: desiste. Quem esperava só ouve depois de a barra estar aberta, para não agir no meio.
        let desistiu = ocupada
        ocupada = false
        defer { if desistiu { responder(false) } }
        guard escondido || !espacadores.isEmpty else { return }
        registrar("barra abre | \(retrato)")
        let mudou = escondido
        escondido = false
        rodada += 1
        coberto = false
        // Mesmo com largura 0, cada um ocupa 16 pt, então só ficam na barra com ela fechada.
        // Tirado ainda largo, o macOS traz os ícones de fora da barra e eles passam do lugar:
        // encolhe antes e só tira depois. Em 0,3 s os ícones já estão quase parados, e o passo
        // de 32 pt que falta vira o fim do mesmo movimento.
        saindo += espacadores
        espacadores = []
        for e in saindo { e.length = 0 }
        if mudou { aoMudar?() }
        let r = rodada
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.rodada == r, !self.escondido, !self.ocupada else { return }
            self.tirarSaindo()
        }
    }

    // Com a barra fechada, um app que abre (no início do Mac, quase todos) ou o Now Playing que aparece pode
    // cair entre a setinha e os espaçadores e ficar à mostra; um monitor que entra muda quantos são precisos.
    // Largo, o quadro da janela de um espaçador não serve (o macOS 27 só aumenta a largura, sem mover a
    // origem), então quem vê o ícone encostado na setinha é a acessibilidade, e o conserto refaz tudo.
    func vigiar() {
        guard escondido, !ocupada, !emPausa else { return }
        guard let j = seta.button?.window, Barra.trecho(seta) != nil, let tela = j.screen else {
            // A setinha foi empurrada para fora: não sobra onde clicar. Ao acordar ou trocar de monitor, o quadro
            // some por um instante: só abre se continuar sumido 1 s depois.
            semSetinha += 1
            guard semSetinha >= 2 else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.vigiar() }
                return
            }
            semSetinha = 0
            registrar("vigia: setinha fora da barra | \(retrato)")
            return mostrar()
        }
        semSetinha = 0
        if espacadores.count != quantos || espacadores.contains(where: { $0.length != Barra.larguraFechada }) {
            return refazer("quantos ou largura mudaram")
        }
        let topo = NSScreen.screens.first?.frame.maxY ?? 0
        let s = CGRect(x: j.frame.minX, y: topo - j.frame.maxY, width: j.frame.width, height: j.frame.height)
        let r = rodada
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let outro = Itens.encostado(naEsquerdaDe: s) else { return }
            DispatchQueue.main.async {
                guard let self, self.rodada == r, self.escondido, !self.ocupada, self.seta.button?.window?.screen == tela else { return }
                self.consertar("\(outro) encostado na setinha")
            }
        }
    }

    // Um ícone caiu entre a setinha e os espaçadores. Os largos ficam onde estão, escondendo o resto, e um
    // novo, estreito, procura o lugar entre a setinha e o ícone. Achou: alarga, e os outros são trocados por
    // novos com a mesma semente, que cai no mesmo vão (largos, os quadros não servem para conferir).
    private func consertar(_ motivo: String) {
        registrar("conserta: \(motivo) | \(retrato)")
        ocupada = true
        rodada += 1
        coberto = true
        tirarSaindo()
        saindo = espacadores
        // Com a semente dos largos, cairia depois do ícone, como eles. O ícone está entre a setinha e ela:
        // começa no meio do caminho entre a maior semente já vista à direita da setinha e ela. Começar logo
        // abaixo da semente cai à direita várias vezes, e cada vez a setinha pula 16 pt.
        let semente = Barra.semente
        // Um piso que não é menor que a semente é de antes de a setinha mudar de chave: não serve, e fica pior se ficar.
        if let p = Barra.piso, p >= semente { Barra.piso = nil }
        let inicio = Barra.piso.map { ($0 + semente) / 2 } ?? semente - 1
        Barra.esquecer(0)
        espacadores = [Barra.novoEspacador(0, semente: inicio)]
        let concluir = { [weak self] in
            guard let self else { return }
            guard self.encaixes()?.first == .colado else {
                // Não achou: volta ao que era e tenta de novo daqui a 30 s.
                NSStatusBar.system.removeStatusItem(self.espacadores[0])
                self.espacadores = self.saindo
                self.saindo = []
                self.pausaAte = Date().addingTimeInterval(30)
                self.ocupada = false
                self.coberto = false
                return registrar("conserto sem lugar | \(self.retrato)")
            }
            self.espacadores[0].length = Barra.larguraFechada
            self.tirarSaindo()
            for i in 1..<self.quantos {
                Barra.esquecer(i)
                let e = Barra.novoEspacador(i, semente: Barra.semente)
                e.length = Barra.larguraFechada
                self.espacadores.append(e)
            }
            self.ocupada = false
            registrar("consertou | \(self.retrato)")
            // O ícone ainda anda por baixo da cobertura enquanto o macOS o leva para fora (0,7 s medido ao fechar).
            let r = self.rodada
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                if let self, self.rodada == r { self.coberto = false }
            }
        }
        procurar(0, semente: inicio, acima: semente, passo: max(0.5, semente - inicio), recriar: false, concluir)
    }

    private func refazer(_ motivo: String) {
        registrar("refaz os espaçadores: \(motivo) | \(retrato)")
        ocupada = true
        rodada += 1
        coberto = false
        for e in espacadores + saindo { NSStatusBar.system.removeStatusItem(e) }
        espacadores = []
        saindo = []
        completar()
        esperarLugar(espacadores) { [weak self] in self?.colar(tentados: []) }
    }

    private func responder(_ fechou: Bool) {
        let fila = esperando
        esperando = []
        fila.forEach { $0(fechou) }
    }

    // MARK: Assentar a setinha

    // A chave de ordem é a distância até a borda direita (a soma das larguras dos ícones que vêm depois), e o macOS
    // só a refaz para quem está na barra quando alguém arrasta um ícone com ⌘. Quem está fora nessa hora, como a lua
    // do Foco desligado, fica com a chave velha: em 19/12 a setinha foi para 161,5 com a lua em 162, e a lua passou a
    // nascer escondida. A folga entre a setinha e o primeiro escondido é a largura dela (161,5 a 185,5): recriada
    // no alto dessa folga, a setinha não sai do lugar e volta a ficar acima de quem estava fora. Um ícone que a
    // pessoa escondeu de propósito estava na barra ao ser arrastado, então segue acima dela.
    var precisaAssentar: Bool {
        get { UserDefaults.standard.object(forKey: "assentar") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "assentar") }
    }

    // `direita`: a soma das larguras dos ícones à direita da setinha. Só com a barra aberta e parada.
    // `trocou` roda com a setinha nova no lugar, antes de a velha sair.
    func assentar(direita: CGFloat, trocou: @escaping () -> Void, _ fim: @escaping () -> Void) {
        guard !escondido, !ocupada, Barra.trecho(seta) != nil else { return fim() }
        ocupada = true
        rodada += 1
        tirarSaindo()
        precisaAssentar = false
        let largura = Double(seta.length)
        tentarAssentar(Double(direita) + largura * 0.85, largura: largura, restam: 8) { [weak self] s in
            guard let self else { return }
            if let s {
                trocou()
                // Os espaçadores cabem no que sobrou da folga; se não, a procura acha.
                Barra.semente = s + largura * 0.07
                Barra.piso = nil
            }
            registrar("assentou: \(s.map { "\($0)" } ?? "sem lugar") | \(self.retrato)")
            self.ocupada = false
            fim()
        }
    }

    // Uma setinha nova ao lado da velha: tem que cair encostada à esquerda dela, sem nenhum ícone no meio.
    private func tentarAssentar(_ s: Double, largura: Double, abaixo: Double? = nil, acima: Double? = nil, restam: Int, _ fim: @escaping (Double?) -> Void) {
        let n = UserDefaults.standard.integer(forKey: "geracaoDaSetinha") + 1
        UserDefaults.standard.set(n, forKey: "geracaoDaSetinha")
        let nome = "setinha-\(n)"
        Barra.definirPosicao(s, nome: nome, sobrescrever: true)
        let nova = NSStatusBar.system.statusItem(withLength: seta.length)
        nova.autosaveName = nome
        nova.button?.image = Estilo.vazia
        esperarLugar([nova]) { [weak self] in
            guard let self else { return }
            let velha = Barra.trecho(self.seta), q = Barra.trecho(nova)
            let encaixe: Encaixe = q.flatMap { q in velha.map { v in q.direita < v.esquerda - 4 ? .aDireita : q.direita - v.esquerda > 4 ? .longe : .colado } } ?? .longe
            registrar("assenta com \(s): \(encaixe.rawValue)")
            if encaixe == .colado {
                let velha = self.seta
                self.seta = nova
                UserDefaults.standard.set(nome, forKey: "nomeDaSetinha")
                fim(s)
                return NSStatusBar.system.removeStatusItem(velha)
            }
            NSStatusBar.system.removeStatusItem(nova)
            UserDefaults.standard.removeObject(forKey: Barra.chave(nome))
            guard restam > 0, velha != nil else { return fim(nil) }
            let direita = encaixe == .aDireita
            let baixo = direita ? s : abaixo, alto = direita ? acima : s
            let proxima = direita ? alto.map { (s + $0) / 2 } ?? s + largura : baixo.map { ($0 + s) / 2 } ?? s - largura * 0.4
            self.tentarAssentar(proxima, largura: largura, abaixo: baixo, acima: alto, restam: restam - 1, fim)
        }
    }

    // MARK: Espaçadores colados na setinha

    private enum Encaixe: String { case colado, aDireita = "à direita", longe }

    // Cada espaçador fora do lugar procura o seu, um de cada vez.
    private func colar(tentados: Set<Int>) {
        guard let e = encaixes() else { return desistir("setinha sem lugar na barra") }
        guard let i = e.indices.first(where: { e[$0] != .colado && !tentados.contains($0) }) else {
            return e.allSatisfy { $0 == .colado } ? fechar() : desistir("espaçador sem lugar: \(e.map(\.rawValue))")
        }
        procurar(i, semente: Barra.semente) { [weak self] in self?.colar(tentados: tentados.union([i])) }
    }

    // Recria o espaçador `i` com nome novo e outra semente até ele ficar colado. Semente pequena demais o põe
    // à direita da setinha; grande demais, depois de algum ícone. Sem os dois limites, anda a partir da última
    // boa em passos que crescem (quase sempre o lugar mudou pouco: um ícone novo do lado); com os dois, fica
    // no meio. `recriar` falso: o item já foi criado com esta semente.
    private func procurar(_ i: Int, semente: Double, abaixo: Double? = nil, acima: Double? = nil, passo: Double = 1, restam: Int = 16,
                          recriar: Bool = true, _ fim: @escaping () -> Void) {
        if recriar {
            NSStatusBar.system.removeStatusItem(espacadores[i])
            Barra.esquecer(i)
            espacadores[i] = Barra.novoEspacador(i, semente: semente)
        }
        esperarLugar([espacadores[i]]) { [weak self] in
            guard let self else { return }
            let e = self.encaixes()?[i]
            registrar("procura \(i) com \(semente): \(e?.rawValue ?? "sem setinha") | \(self.retrato)")
            switch e {
            case .colado?:
                Barra.semente = semente
                fim()
            case nil:
                fim()
            case _ where restam == 0:
                fim()
            case .aDireita?:
                Barra.piso = max(Barra.piso ?? semente, semente)
                let s = acima.map { (semente + $0) / 2 } ?? semente + passo
                self.procurar(i, semente: s, abaixo: semente, acima: acima, passo: passo * 4, restam: restam - 1, fim)
            case .longe?:
                let s = abaixo.map { ($0 + semente) / 2 } ?? max(semente - passo, semente / 2)
                self.procurar(i, semente: s, abaixo: abaixo, acima: semente, passo: passo * 4, restam: restam - 1, fim)
            }
        }
    }

    private func fechar() {
        let antes = Barra.trecho(seta)
        ocupada = false
        let mudou = !escondido
        escondido = true
        aplicarLargura()
        registrar("barra fechou | \(retrato)")
        if mudou { aoMudar?() }
        responder(true)
        let r = rodada
        // O macOS pode ainda informar o quadro de antes de um item recriado: confere de novo já largo.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, self.rodada == r, self.escondido else { return }
            if let antes, let agora = Barra.trecho(self.seta), agora.esquerda - antes.esquerda > Barra.larguraFechada / 2 {
                registrar("setinha empurrada (\(antes.esquerda) -> \(agora.esquerda)): abre de novo")
                return self.mostrar()
            }
            self.vigiar()
        }
    }

    // Não achou lugar: tira os espaçadores e fica aberta, em vez de esconder pela metade ou empurrar a setinha.
    private func desistir(_ motivo: String) {
        registrar("desiste: \(motivo) | \(retrato)")
        pausaAte = Date().addingTimeInterval(30)
        ocupada = false
        coberto = false
        let mudou = escondido
        escondido = false
        for e in espacadores + saindo { NSStatusBar.system.removeStatusItem(e) }
        espacadores = []
        saindo = []
        if mudou { aoMudar?() }
        responder(false)
    }

    // Na barra de cada tela os itens ficam à mesma distância da borda direita, e cada item pode estar numa
    // tela diferente (medido: dois itens da mesma Cortina, um em cada). Por isso tudo se mede da borda
    // direita da tela do próprio item: `direita` e `esquerda` são as distâncias das duas bordas dele.
    private struct Trecho { let direita: CGFloat; let esquerda: CGFloat }

    // Sem quadro: ainda não posto, ou empurrado para fora da barra (longe demais à esquerda).
    private static func trecho(_ item: NSStatusItem) -> Trecho? {
        guard let j = item.button?.window, j.frame.origin != .zero, j.frame.width > 0, let t = j.screen else { return nil }
        return Trecho(direita: t.frame.maxX - j.frame.maxX, esquerda: t.frame.maxX - j.frame.minX)
    }

    // Colado: encostado na setinha, direto ou atrás de outros colados (a ordem entre eles não importa).
    // Nil: a setinha não está na barra, não há o que medir. Só vale com os espaçadores estreitos.
    private func encaixes() -> [Encaixe]? {
        guard let s = Barra.trecho(seta) else { return nil }
        var resultado = [Encaixe](repeating: .longe, count: espacadores.count)
        var fila: [(Int, Trecho)] = []
        for (i, e) in espacadores.enumerated() {
            guard let q = Barra.trecho(e) else { continue }
            if q.direita < s.esquerda - 4 { resultado[i] = .aDireita } else { fila.append((i, q)) }
        }
        var borda = s.esquerda
        for (i, q) in fila.sorted(by: { $0.1.direita < $1.1.direita }) {
            if q.direita - borda > 4 { break }
            resultado[i] = .colado
            borda = q.esquerda
        }
        return resultado
    }

    // O macOS leva um instante para pôr um item novo na barra, mais ainda com o Mac ocupado, e um item
    // recriado pode informar por um momento o quadro do anterior. Espera 0,2 s e, depois, até eles terem
    // lugar (no máximo 0,8 s: sem lugar até lá, ficou fora da barra; se só demorou, a busca volta para ele).
    private func esperarLugar(_ itens: [NSStatusItem], restam: Int = 6, primeira: Bool = true, _ fim: @escaping () -> Void) {
        let r = rodada
        DispatchQueue.main.asyncAfter(deadline: .now() + (primeira ? 0.2 : 0.1)) { [weak self] in
            guard let self, self.rodada == r, self.ocupada else { return }
            if restam == 0 || itens.allSatisfy({ Barra.trecho($0) != nil }) { fim() } else { self.esperarLugar(itens, restam: restam - 1, primeira: false, fim) }
        }
    }

    // O vão que o espaçador colado na setinha abre na barra da tela `t`, em coordenadas do Cocoa.
    func vao(na t: NSScreen) -> CGRect? {
        guard escondido, !ocupada, !espacadores.isEmpty, let s = Barra.trecho(seta) else { return nil }
        let fim = t.frame.maxX - s.esquerda
        let x = max(t.frame.minX, fim - Barra.larguraFechada - 16)
        return CGRect(x: x, y: t.frame.maxY - NSStatusBar.system.thickness, width: fim - x, height: NSStatusBar.system.thickness)
    }

    // Para o registro: setinha e espaçadores (distâncias da borda direita, ou "fora"), semente e largura.
    var retrato: String {
        func x(_ i: NSStatusItem) -> String { Barra.trecho(i).map { "\(Int($0.direita))-\(Int($0.esquerda))" } ?? "fora" }
        return "setinha \(x(seta)) " + espacadores.enumerated().map { i, e in
            "\(Barra.nomeEspacador(i))=\(UserDefaults.standard.object(forKey: Barra.chave(Barra.nomeEspacador(i))) ?? "nil") \(x(e)) w\(Int(e.length))"
        }.joined(separator: " ")
    }

    private func tirarSaindo() {
        for e in saindo { NSStatusBar.system.removeStatusItem(e) }
        saindo = []
    }

    private func aplicarLargura() {
        let largura = escondido ? Barra.larguraFechada : 0
        for e in espacadores where e.length != largura { e.length = largura }
    }

    private static var larguraFechada: CGFloat {
        let menor = NSScreen.screens.map(\.frame.width).min() ?? 1728
        return max(300, (menor / 2).rounded(.down) - folga)
    }

    // A tela mais estreita limita a largura de cada um; a mais larga decide quantos são
    // precisos. Os ícones e menus sempre ocupam pelo menos 300 pt.
    private var quantos: Int {
        let maior = NSScreen.screens.map(\.frame.width).max() ?? 1728
        return max(2, Int(((maior - 300) / Barra.larguraFechada).rounded(.up)))
    }

    // Os que faltam entram com o nome de antes e a última semente boa. Ao sair da barra, o macOS apaga a
    // semente do nome; se o MenuBarAgent guardou uma chave para esse nome, vale a dele.
    private func completar() {
        guard espacadores.count < quantos else { return }
        for i in espacadores.count..<quantos { espacadores.append(Barra.novoEspacador(i, semente: Barra.semente)) }
    }

    // MARK: Preferências

    private static var nomeDaSetinha: String { UserDefaults.standard.string(forKey: "nomeDaSetinha") ?? "setinha" }

    // A última semente que deixou um espaçador colado, guardada entre aberturas do app.
    private static var semente: Double {
        get { UserDefaults.standard.object(forKey: "semente") as? Double ?? posicaoInicial + 0.5 }
        set { UserDefaults.standard.set(newValue, forKey: "semente") }
    }

    // A maior semente já vista cair à direita da setinha: a da setinha é maior que ela. Só um palpite para
    // começar a procura: arrastar a setinha com ⌘ a muda, e a procura acha o lugar mesmo com ela errada.
    private static var piso: Double? {
        get { UserDefaults.standard.object(forKey: "piso") as? Double }
        set { UserDefaults.standard.set(newValue, forKey: "piso") }
    }

    private static func novoEspacador(_ i: Int, semente: Double) -> NSStatusItem {
        let nome = nomeEspacador(i)
        definirPosicao(semente, nome: nome, sobrescrever: true)
        let item = NSStatusBar.system.statusItem(withLength: 0)
        item.autosaveName = nome
        item.button?.isEnabled = false
        return item
    }

    // Uma semente nova só vale para um nome novo, então cada busca usa outro nome.
    private static func nomeEspacador(_ i: Int) -> String {
        "espaco\(i)-\(UserDefaults.standard.integer(forKey: "geracao\(i)"))"
    }

    private static func esquecer(_ i: Int) {
        let d = UserDefaults.standard
        d.removeObject(forKey: chave(nomeEspacador(i)))
        d.set(d.integer(forKey: "geracao\(i)") + 1, forKey: "geracao\(i)")
    }

    // Sementes de nomes que não se usam mais (de buscas antigas, ou da setinha da versão 1.0).
    private static func limparPreferencias() {
        let d = UserDefaults.standard
        let atuais = Set((0..<8).map { chave(nomeEspacador($0)) } + [chave(nomeDaSetinha)])
        for k in d.dictionaryRepresentation().keys where k.hasPrefix("NSStatusItem Preferred Position") && !atuais.contains(k) {
            d.removeObject(forKey: k)
        }
    }

    private static func chave(_ nome: String) -> String { "NSStatusItem Preferred Position \(nome)" }

    private static func definirPosicao(_ posicao: Double, nome: String, sobrescrever: Bool) {
        let chave = chave(nome)
        if sobrescrever || UserDefaults.standard.object(forKey: chave) == nil { UserDefaults.standard.set(posicao, forKey: chave) }
    }
}
