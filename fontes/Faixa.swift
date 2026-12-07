import AppKit

// Os ícones escondidos numa faixa de vidro logo abaixo da barra. Abrir a barra faz o macOS trazê-los
// deslizando do fim dos menus do app da frente (meio monitor de caminho); aqui cada um só aparece no lugar.
final class Faixa: NSPanel {
    var aoEscolher: ((ItemBarra) -> Void)?
    private let vidro = NSGlassEffectView()
    private let fileira = NSView()
    private var botoes: [BotaoDaFaixa] = []
    private(set) var aberta = false

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .popUpMenu
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        vidro.contentView = fileira
        contentView = vidro
    }

    // `setaCocoa`: o quadro da setinha na tela; a faixa sai debaixo dela, para a esquerda.
    func abrir(_ itens: [ItemBarra], sob setaCocoa: NSRect, tela: NSScreen, alturaDaBarra: CGFloat, escuro: Bool, aviso: String?) {
        appearance = NSAppearance(named: escuro ? .darkAqua : .aqua)
        vidro.tintColor = escuro ? NSColor.black.withAlphaComponent(0.35) : NSColor.white.withAlphaComponent(0.3)
        botoes.forEach { $0.removeFromSuperview() }
        fileira.subviews.forEach { $0.removeFromSuperview() }
        botoes = []

        let margem: CGFloat = 6, altura: CGFloat = 28
        var x = margem
        if itens.isEmpty || aviso != nil {
            let t = NSTextField(labelWithString: aviso ?? texto("Nada escondido. Segure ⌘ e arraste um ícone para a esquerda da bolinha.",
                                                                "Nothing hidden. Hold ⌘ and drag an icon left of the dot."))
            t.font = .systemFont(ofSize: 12)
            t.textColor = .secondaryLabelColor
            t.sizeToFit()
            t.frame.origin = NSPoint(x: 12, y: (altura + 2 * margem - t.frame.height) / 2)
            fileira.addSubview(t)
            x = t.frame.maxX + 12 - margem
        }
        for item in itens {
            let b = BotaoDaFaixa(item: item, altura: altura)
            b.frame.origin = NSPoint(x: x, y: margem)
            b.aoClicar = { [weak self] in self?.escolheu($0) }
            fileira.addSubview(b)
            botoes.append(b)
            x += b.frame.width
        }
        let tamanho = NSSize(width: x + margem, height: altura + 2 * margem)
        vidro.cornerRadius = tamanho.height / 2
        let direita = min(setaCocoa.maxX + 10, tela.frame.maxX - 6)
        let topo = tela.frame.maxY - alturaDaBarra - 6
        let quadro = NSRect(x: max(tela.frame.minX + 6, direita - tamanho.width), y: topo - tamanho.height, width: tamanho.width, height: tamanho.height)

        // Desce 6 pt enquanto aparece; os ícones entram um a um, do mais perto da bolinha para longe.
        setFrame(quadro.offsetBy(dx: 0, dy: 6), display: false)
        alphaValue = 0
        orderFrontRegardless()
        aberta = true
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.18
            c.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
            animator().setFrame(quadro, display: true)
        }
        for (i, b) in botoes.reversed().enumerated() { b.aparecer(depois: 0.03 * Double(i)) }
    }

    func fechar(rapido: Bool = false) {
        guard aberta else { return }
        aberta = false
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = rapido ? 0.08 : 0.14
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, !self.aberta else { return }
            self.orderOut(nil)
        })
    }

    func contem(_ p: NSPoint) -> Bool { aberta && frame.contains(p) }

    private func escolheu(_ item: ItemBarra) {
        fechar(rapido: true)
        aoEscolher?(item)
    }

    override var canBecomeKey: Bool { false }
}

private final class BotaoDaFaixa: NSView {
    let item: ItemBarra
    var aoClicar: ((ItemBarra) -> Void)?
    private let imagem = NSImageView()
    private let fundo = CALayer()

    init(item: ItemBarra, altura: CGFloat) {
        self.item = item
        let largura = max(item.imagem?.size.width ?? 30, 24)
        super.init(frame: NSRect(x: 0, y: 0, width: largura, height: altura))
        wantsLayer = true
        fundo.frame = bounds.insetBy(dx: 1, dy: 1)
        fundo.cornerRadius = (altura - 2) / 2
        fundo.backgroundColor = NSColor.labelColor.withAlphaComponent(0.14).cgColor
        fundo.opacity = 0
        layer?.addSublayer(fundo)
        if let foto = item.imagem {
            imagem.image = foto
            imagem.imageScaling = .scaleNone
            imagem.frame = NSRect(x: (largura - foto.size.width) / 2, y: (altura - foto.size.height) / 2, width: foto.size.width, height: foto.size.height)
        } else {
            // Sem a permissão de Gravação de Tela: o ícone do app no lugar do da barra.
            imagem.image = item.icone
            imagem.imageScaling = .scaleProportionallyUpOrDown
            imagem.frame = NSRect(x: (largura - 18) / 2, y: (altura - 18) / 2, width: 18, height: 18)
        }
        addSubview(imagem)
        imagem.wantsLayer = true
        toolTip = item.descricao.isEmpty ? item.nome : item.descricao
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    func aparecer(depois atraso: Double) {
        guard let l = imagem.layer else { return }
        // Cresce a partir do centro do ícone, não do canto.
        l.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        l.position = CGPoint(x: imagem.frame.midX, y: imagem.frame.midY)
        let agora = l.convertTime(CACurrentMediaTime(), from: nil) + atraso
        let opa = CABasicAnimation(keyPath: "opacity")
        opa.fromValue = 0
        opa.toValue = 1
        opa.duration = 0.16
        let escala = CASpringAnimation(keyPath: "transform.scale")
        escala.fromValue = 0.55
        escala.toValue = 1
        escala.damping = 15
        escala.stiffness = 320
        escala.duration = escala.settlingDuration
        for a in [opa, escala] as [CAAnimation] {
            a.beginTime = agora
            a.fillMode = .backwards
            l.add(a, forKey: a is CASpringAnimation ? "escala" : "opacidade")
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { toolTip }
    override func accessibilityPerformPress() -> Bool {
        aoClicar?(item)
        return true
    }
    override func mouseEntered(with event: NSEvent) { fundo.opacity = 1 }
    override func mouseExited(with event: NSEvent) { fundo.opacity = 0 }
    override func mouseDown(with event: NSEvent) { fundo.backgroundColor = NSColor.labelColor.withAlphaComponent(0.24).cgColor }
    override func mouseUp(with event: NSEvent) {
        fundo.backgroundColor = NSColor.labelColor.withAlphaComponent(0.14).cgColor
        if bounds.contains(convert(event.locationInWindow, from: nil)) { aoClicar?(item) }
    }
}

// O macOS só abre o menu do ícone de um app quando o ícone está na barra. Para clicar num deles sem que
// ele apareça entrando e saindo, a barra abre por baixo de uma foto dela mesma, tirada antes de abrir.
// A foto deixa o clique passar e fica abaixo dos menus, que abrem por cima dela.
final class Veu {
    private var paineis: [NSPanel] = []
    var ativo: Bool { !paineis.isEmpty }

    // `partes`: o quadro da barra de cada tela, em coordenadas do Cocoa, e a foto dele.
    func cobrir(_ partes: [(NSRect, CGImage)]) {
        tirar(depois: 0)
        for (quadro, foto) in partes {
            let p = NSPanel(contentRect: quadro, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
            p.isOpaque = true
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.isReleasedWhenClosed = false
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            let v = NSImageView(frame: NSRect(origin: .zero, size: quadro.size))
            v.image = NSImage(cgImage: foto, size: quadro.size)
            v.imageScaling = .scaleAxesIndependently
            p.contentView = v
            p.orderFrontRegardless()
            paineis.append(p)
        }
    }

    // Some aos poucos depois de `atraso`, o tempo de a barra fechar por baixo.
    func tirar(depois atraso: TimeInterval = 0.7) {
        let saindo = paineis
        paineis = []
        guard !saindo.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + atraso) {
            NSAnimationContext.runAnimationGroup({ c in
                c.duration = atraso > 0 ? 0.15 : 0
                saindo.forEach { $0.animator().alphaValue = 0 }
            }, completionHandler: { saindo.forEach { $0.orderOut(nil) } })
        }
    }
}
