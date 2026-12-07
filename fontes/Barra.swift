import AppKit

// Esconde ícones empurrando-os para fora da barra com espaçadores à esquerda da setinha.
// Não usa o "modo prova" do macOS 27 (o que o Hidden Bar usa), que trava o relógio e as notificações.
final class Barra {
    // Medido no macOS 27.2.1: um item que chega à metade da tela é descartado, e perto dela
    // o sistema mostra o botão «. Com esta folga, e ao menos dois espaçadores, o « não aparece.
    private static let folga: CGFloat = 60
    // Posição inicial da setinha: à esquerda dos ícones do sistema.
    private static let posicaoInicial = 167.0

    private(set) var escondido = false
    var aoMudar: (() -> Void)?

    let seta: NSStatusItem
    private var espacadores: [NSStatusItem] = []
    private var ajustando = false
    // Mexendo nos espaçadores: a barra ainda não está no lugar.
    var ocupada: Bool { ajustando }
    private var lugares: [Int: Double] = [:]
    // Espaçadores já encolhidos, a caminho de sair da barra.
    private var saindo: [NSStatusItem] = []
    // Muda a cada abrir: uma espera de antes dele não vale mais.
    private var rodada = 0
    // Última posição em que um espaçador ficou colado: quase sempre serve de novo.
    private var ultimaBoa = Barra.posicaoInicial + 1

    init() {
        Barra.definirPosicao(Barra.posicaoInicial, nome: "setinha")
        seta = NSStatusBar.system.statusItem(withLength: 26)
        seta.autosaveName = "setinha"
    }

    // MARK: Abrir e fechar

    func esconder() {
        guard !escondido, !ajustando else { return }
        // Fechou de novo antes de eles saírem: basta alargar outra vez.
        if saindo.count == quantos {
            espacadores = saindo
            saindo = []
            return fechar()
        }
        tirarSaindo()
        // Já se sabe onde ficam: entram largos, e os ícones somem de uma vez, sem antes dar um passo.
        if espacadores.isEmpty, (0..<quantos).allSatisfy({ lugares[$0] != nil }) {
            completarEspacadores(largura: Barra.larguraFechada)
            fechar()
            ajustando = true
            return esperarLugar { [weak self] in
                self?.alinhar { self?.aplicarLargura() }
            }
        }
        if completarEspacadores() {
            ajustando = true
            esperarLugar { [weak self] in
                self?.ajustando = false
                self?.esconder()
            }
            return
        }
        alinhar { [weak self] in self?.fechar() }
    }

    // As posições guardadas não servem mais: no próximo fechar, os espaçadores procuram o lugar.
    func esquecerLugares() { lugares = [:] }

    private func fechar() {
        let antes = distanciaDaBorda
        escondido = true
        aplicarLargura()
        aoMudar?()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.conferirSeta(antes) }
    }

    // Se a setinha foi empurrada junto com os ícones, não sobra onde clicar: abre de novo.
    private func conferirSeta(_ antes: CGFloat?) {
        guard escondido, let antes, let agora = distanciaDaBorda, agora - antes > Barra.larguraFechada / 2 else { return }
        mostrar()
    }

    private var distanciaDaBorda: CGFloat? {
        guard let j = seta.button?.window, let t = j.screen else { return nil }
        return t.frame.maxX - j.frame.maxX
    }

    func mostrar() {
        guard escondido else { return }
        escondido = false
        rodada += 1
        ajustando = false
        // Mesmo com largura 0, cada um ocupa 16 pt, então só ficam na barra com ela fechada.
        // Ao tirar um item, o macOS apaga a posição dele: guarda antes, para devolver ao mesmo lugar.
        for (i, _) in espacadores.enumerated() {
            lugares[i] = UserDefaults.standard.object(forKey: Barra.chave(Barra.nomeEspacador(i))) as? Double
        }
        // Tirado ainda largo, o macOS traz os ícones de fora da barra e eles passam do lugar.
        // Encolhido antes, eles só aparecem onde ficam.
        saindo += espacadores
        espacadores = []
        for e in saindo { e.length = 0 }
        aoMudar?()
        let r = rodada
        // Tirados junto com o encolher, o macOS faz as duas coisas como uma só, e eles passam do lugar.
        // Em 0,3 s os ícones já estão quase parados, e o passo de 32 pt que falta vira o fim do mesmo movimento.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.rodada == r, !self.escondido else { return }
            self.tirarSaindo()
        }
    }

    private func tirarSaindo() {
        for e in saindo { NSStatusBar.system.removeStatusItem(e) }
        saindo = []
    }

    // O vão que o espaçador abre na barra. Na tela em que ele não coube, não há vão.
    var vao: CGRect? {
        guard escondido, let s = seta.button?.window?.frame else { return nil }
        return espacadores.compactMap { $0.button?.window?.frame }.first { abs($0.maxX - s.minX) <= 4 }
    }

    // Um monitor entrou ou saiu.
    func telasMudaram() {
        if escondido, espacadores.count < quantos {
            mostrar()
            tirarSaindo()
            esconder()
        } else {
            aplicarLargura()
        }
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

    @discardableResult
    private func completarEspacadores(largura: CGFloat = 0) -> Bool {
        guard espacadores.count < quantos else { return false }
        for i in espacadores.count..<quantos {
            espacadores.append(Barra.novoEspacador(i, posicao: lugares[i] ?? Barra.posicaoInicial + Double(i + 1), largura: largura))
        }
        return true
    }

    // MARK: Espaçadores colados na setinha

    // Se a setinha foi arrastada, ou um ícone caiu entre ela e um espaçador, recria o
    // espaçador no lugar certo. O app só escolhe a posição de um item novo, então procura
    // por tentativa até ficar colado.
    private func alinhar(_ fim: @escaping () -> Void) {
        ajustando = true
        consertar(restam: espacadores.count) { [weak self] in
            self?.ajustando = false
            fim()
        }
    }

    private func consertar(restam: Int, _ fim: @escaping () -> Void) {
        guard restam > 0, let i = espacadores.indices.first(where: { desvio($0) != 0 }) else { return fim() }
        procurar(i, em: ultimaBoa, de: 0, ate: 1600, tentativas: 18) { [weak self] in self?.consertar(restam: restam - 1, fim) }
    }

    // Um ícone pode deixar menos de um ponto de vaga ao lado da setinha, daí tantas tentativas.
    private func procurar(_ i: Int, em posicao: Double, de: Double, ate: Double, tentativas: Int, _ fim: @escaping () -> Void) {
        NSStatusBar.system.removeStatusItem(espacadores[i])
        Barra.esquecer(i)
        espacadores[i] = Barra.novoEspacador(i, posicao: posicao)
        esperarLugar { [weak self] in
            guard let self else { return }
            let d = self.desvio(i)
            if d == 0, self.temLugar(self.espacadores[i]) { self.ultimaBoa = posicao }
            if d == 0 || tentativas == 0 { return fim() }
            let (de, ate) = d > 0 ? (de, posicao) : (posicao, ate)
            // Sem vaga, para à esquerda da setinha: à direita, ele a empurraria para fora da barra.
            self.procurar(i, em: tentativas == 1 ? ate : (de + ate) / 2, de: de, ate: ate, tentativas: tentativas - 1, fim)
        }
    }

    // O macOS leva um instante para colocar um item novo, mais ainda com o Mac ocupado.
    // Medir antes disso daria o encaixe por certo.
    private func esperarLugar(_ restam: Int = 10, _ fim: @escaping () -> Void) {
        let r = rodada
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, self.rodada == r else { return }
            if restam == 0 || self.espacadores.allSatisfy(self.temLugar) { fim() } else { self.esperarLugar(restam - 1, fim) }
        }
    }

    private func temLugar(_ item: NSStatusItem) -> Bool {
        guard let j = item.button?.window, j.frame.origin != .zero else { return false }
        return j.screen == seta.button?.window?.screen
    }

    // 0: colado na setinha (direto ou atrás de outro espaçador, a ordem entre eles não importa).
    // 1: longe demais, à esquerda. -1: à direita da setinha.
    // Sem posição definida pelo macOS conta como certo: não há o que medir.
    private func desvio(_ i: Int) -> Int {
        func quadro(_ item: NSStatusItem) -> CGRect? {
            guard let j = item.button?.window, j.frame.origin != .zero, j.screen == seta.button?.window?.screen else { return nil }
            return j.frame
        }
        guard let s = quadro(seta), let alvo = quadro(espacadores[i]) else { return 0 }
        if alvo.maxX > s.minX + 4 { return -1 }
        var borda = s.minX
        for q in espacadores.compactMap(quadro).filter({ $0.maxX <= s.minX + 4 }).sorted(by: { $0.maxX > $1.maxX }) {
            if borda - q.maxX > 4 { return 1 }
            if q == alvo { return 0 }
            borda = q.minX
        }
        return 1
    }

    // MARK: Itens

    private static func novoEspacador(_ i: Int, posicao: Double, largura: CGFloat = 0) -> NSStatusItem {
        let nome = nomeEspacador(i)
        definirPosicao(posicao, nome: nome)
        let item = NSStatusBar.system.statusItem(withLength: largura)
        item.autosaveName = nome
        item.button?.isEnabled = false
        return item
    }

    // A posição pedida só vale na primeira vez que o macOS vê um nome, então cada recriação usa um nome novo.
    private static func nomeEspacador(_ i: Int) -> String {
        "espaco\(i)-\(UserDefaults.standard.integer(forKey: "geracao\(i)"))"
    }

    private static func esquecer(_ i: Int) {
        let d = UserDefaults.standard
        for chave in d.dictionaryRepresentation().keys where chave.hasSuffix(nomeEspacador(i)) { d.removeObject(forKey: chave) }
        d.set(d.integer(forKey: "geracao\(i)") + 1, forKey: "geracao\(i)")
    }

    private static func chave(_ nome: String) -> String { "NSStatusItem Preferred Position \(nome)" }

    private static func definirPosicao(_ posicao: Double, nome: String) {
        let chave = chave(nome)
        if UserDefaults.standard.object(forKey: chave) == nil { UserDefaults.standard.set(posicao, forKey: chave) }
    }
}
