import AppKit
import QuartzCore

// Ao abrir, o macOS traz os ícones escondidos deslizando do fim dos menus do app da frente (meio monitor
// de caminho) e, ao fechar, os leva de volta para lá. Não há como mudar isso dentro da barra. Então, enquanto
// ele mexe neles, uma foto da barra cobre o trecho à esquerda da setinha, e nela cada ícone só aparece ou some
// no próprio lugar. Quando os de verdade param, a foto sai: por baixo, a barra está igual a ela.
final class Palco {
    struct Cena {
        // O trecho coberto, em coordenadas do Cocoa, e a foto dele.
        let quadro: NSRect
        let fundo: CGImage
        // Um retalho da barra sem os ícones por cima do `fundo`, para eles sumirem sem deixar a foto deles.
        var retalho: (CGImage, NSRect)? = nil
        // Os ícones, com um número (o lugar na lista da Cortina) e o quadro dentro do trecho.
        var icones: [(Int, NSImage, NSRect)] = []
        // O x da setinha nesta tela, em coordenadas do Cocoa.
        var setaX: CGFloat = 0
        // As pílulas (Atividades ao Vivo) que andam junto: a foto delas, de onde estão e para onde vão, dentro do trecho.
        // O macOS as empurra para o lado quando os ícones entram ou saem; o `fundo` já vem sem elas.
        var pilulas: [(CGImage, NSRect, NSRect)] = []
    }

    private var paineis: [NSPanel] = []
    // Por painel: a setinha e a camada de cada ícone, para `rearrumar`.
    private var montados: [(cena: Cena, raiz: CALayer, camadas: [Int: CALayer])] = []
    // As camadas das pílulas, com a borda esquerda do trecho em que estão, para `acertarPilulas`.
    private var pilulas: [(camada: CALayer, trecho: CGFloat)] = []
    var ativo: Bool { !paineis.isEmpty }

    // `entrando`: os ícones crescem e aparecem, do mais perto da setinha para longe.
    // Senão, encolhem e somem, do mais longe para perto.
    func mostrar(_ cenas: [Cena], entrando: Bool) {
        tirar(depois: 0, devagar: false)
        for cena in cenas {
            let p = NSPanel(contentRect: cena.quadro, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            // Acima da barra e abaixo dos menus que abrirem nela.
            p.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
            // Transparente por baixo da foto: `rearrumar` abre buracos nela.
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.isReleasedWhenClosed = false
            p.animationBehavior = .none
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            let raiz = NSView(frame: NSRect(origin: .zero, size: cena.quadro.size))
            raiz.wantsLayer = true
            let camada = raiz.layer!
            camada.contents = cena.fundo
            camada.contentsGravity = .resize
            if let (img, q) = cena.retalho {
                let r = CALayer()
                r.frame = q
                r.contents = img
                r.contentsGravity = .resize
                camada.addSublayer(r)
            }
            let ordem = entrando ? cena.icones.sorted { $0.2.midX > $1.2.midX } : cena.icones.sorted { $0.2.midX < $1.2.midX }
            var camadas: [Int: CALayer] = [:]
            for (i, (id, img, q)) in ordem.enumerated() {
                let l = CALayer()
                l.frame = q
                l.contents = img.layerContents(forContentsScale: p.backingScaleFactor)
                l.contentsScale = p.backingScaleFactor
                l.contentsGravity = .resize
                camada.addSublayer(l)
                camadas[id] = l
                animar(l, entrando: entrando, atraso: 0.03 * Double(i))
            }
            for (img, de, para) in cena.pilulas {
                let l = CALayer()
                l.frame = para
                l.contents = img
                l.contentsScale = p.backingScaleFactor
                l.contentsGravity = .resize
                camada.addSublayer(l)
                deslizar(l, de: de, entrando: entrando, icones: ordem.count)
                pilulas.append((l, cena.quadro.minX))
            }
            p.contentView = raiz
            p.orderFrontRegardless()
            paineis.append(p)
            montados.append((cena, camada, camadas))
        }
    }

    private func animar(_ l: CALayer, entrando: Bool, atraso: Double) {
        let agora = l.convertTime(CACurrentMediaTime(), from: nil) + atraso
        let opa = CABasicAnimation(keyPath: "opacity")
        opa.fromValue = entrando ? 0 : 1
        opa.toValue = entrando ? 1 : 0
        opa.duration = entrando ? 0.16 : 0.14
        let escala: CABasicAnimation
        if entrando {
            let mola = CASpringAnimation(keyPath: "transform.scale")
            mola.damping = 15
            mola.stiffness = 320
            mola.duration = mola.settlingDuration
            escala = mola
        } else {
            escala = CABasicAnimation(keyPath: "transform.scale")
            escala.duration = 0.14
            escala.timingFunction = CAMediaTimingFunction(name: .easeIn)
        }
        escala.fromValue = entrando ? 0.55 : 1
        escala.toValue = entrando ? 1 : 0.6
        if !entrando { l.opacity = 0 }
        for a in [opa, escala] as [CAAnimation] {
            a.beginTime = agora
            a.fillMode = .backwards
            l.add(a, forKey: nil)
        }
    }

    // A pílula vai de `de` até onde o `frame` dela está, no mesmo tempo dos ícones: começa com eles e chega quando o
    // último acaba de aparecer (ou de sumir), sem passar do lugar. Com a mola do macOS (passava uns 23 pt e voltava,
    // e saía 0,1 s depois) e, ao fechar, 0,45 s de caminho com os ícones já sumidos, ela parecia andar sozinha (15/12).
    private func deslizar(_ l: CALayer, de: NSRect, entrando: Bool, icones n: Int) {
        let a = CABasicAnimation(keyPath: "position")
        a.fromValue = NSValue(point: CGPoint(x: de.midX, y: de.midY))
        a.toValue = NSValue(point: l.position)
        a.duration = 0.03 * Double(max(0, n - 1)) + (entrando ? 0.24 : 0.2)
        // Ao abrir, empurrada pelos ícones que entram: sai rápido e assenta. Ao fechar, acompanha os que somem.
        a.timingFunction = entrando ? CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.3, 1) : CAMediaTimingFunction(name: .easeInEaseOut)
        a.beginTime = l.convertTime(CACurrentMediaTime(), from: nil)
        a.fillMode = .backwards
        l.add(a, forKey: "andar")
    }

    // O lugar para onde a pílula vai é uma previsão (muda com o ícone da ponta, ou se entrou um novo com a barra
    // fechada). Com o de verdade em mãos, ela termina o caminho nele: errada por 5 pt, aparecia dobrada quando o
    // Palco saía (21/12). `lugares`: a borda esquerda de cada uma, na tela.
    func acertarPilulas(_ lugares: [CGFloat], ate limite: CGFloat) {
        guard lugares.count == pilulas.count else { return }
        for ((l, trecho), x) in zip(pilulas, lugares) {
            let dx = x - trecho - l.frame.minX
            guard abs(dx) >= 0.5, abs(dx) <= limite else { continue }
            let a = CABasicAnimation(keyPath: "position")
            a.fromValue = NSValue(point: l.presentation()?.position ?? l.position)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            l.position.x += dx
            CATransaction.commit()
            a.toValue = NSValue(point: l.position)
            a.duration = 0.25
            a.timingFunction = CAMediaTimingFunction(name: .easeOut)
            l.add(a, forKey: "andar")
        }
    }

    // Os ícones da barra mudaram enquanto ela estava fechada (app aberto ou fechado). Por baixo, os de verdade
    // já pararam no lugar novo. Na foto, cada ícone que ficou desliza até lá (`desvio`: número -> quanto andou),
    // o que saiu encolhe, e no lugar de cada novo (`novos`: da borda esquerda da setinha, x e largura) a foto
    // esmaece e deixa ver o de verdade. Sem foto nova: ela acenderia o aviso de gravação.
    static let tempoRearrumando: TimeInterval = 0.3

    func rearrumar(desvio: [Int: CGFloat], novos: [(x: CGFloat, largura: CGFloat)]) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for (cena, raiz, camadas) in montados {
            for (id, l) in camadas {
                guard let dx = desvio[id] else {
                    animar(l, entrando: false, atraso: 0)
                    continue
                }
                guard abs(dx) >= 0.5 else { continue }
                let de = l.position
                l.position = CGPoint(x: de.x + dx, y: de.y)
                let a = CABasicAnimation(keyPath: "position")
                a.fromValue = NSValue(point: de)
                a.duration = 0.25
                a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                l.add(a, forKey: "andar")
            }
            guard !novos.isEmpty else { continue }
            // Máscara: tudo, menos os buracos; em cada buraco, uma tampa que esmaece.
            let tamanho = raiz.bounds
            // Juntos quando se encostam: na regra par-ímpar, dois buracos sobrepostos voltariam a tampar.
            var buracos: [CGRect] = []
            for n in novos.sorted(by: { $0.x < $1.x }) {
                let b = CGRect(x: cena.setaX - cena.quadro.minX + n.x - 2, y: 0, width: n.largura + 4, height: tamanho.height)
                if let u = buracos.last, u.maxX >= b.minX { buracos[buracos.count - 1] = u.union(b) } else { buracos.append(b) }
            }
            let mascara = CALayer()
            mascara.frame = tamanho
            let resto = CAShapeLayer()
            resto.frame = tamanho
            let caminho = CGMutablePath()
            caminho.addRect(tamanho)
            buracos.forEach { caminho.addRect($0) }
            resto.path = caminho
            resto.fillRule = .evenOdd
            resto.fillColor = NSColor.black.cgColor
            mascara.addSublayer(resto)
            for b in buracos {
                let tampa = CALayer()
                tampa.frame = b
                tampa.backgroundColor = NSColor.black.cgColor
                tampa.opacity = 0
                let a = CABasicAnimation(keyPath: "opacity")
                a.fromValue = 1
                a.duration = 0.25
                tampa.add(a, forKey: nil)
                mascara.addSublayer(tampa)
            }
            raiz.mask = mascara
        }
    }

    // Quanto tempo as animações de `n` ícones levam para acabar.
    static func duracao(_ n: Int) -> TimeInterval { 0.03 * Double(max(0, n - 1)) + 0.3 }

    func tirar(depois atraso: TimeInterval = 0, devagar: Bool = true) {
        let saindo = paineis
        paineis = []
        montados = []
        pilulas = []
        guard !saindo.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + atraso) {
            guard devagar else { return saindo.forEach { $0.orderOut(nil) } }
            NSAnimationContext.runAnimationGroup({ c in
                // Um pouco de cruzamento: a barra da tela que não está em uso pode ter mudado de tom desde a foto.
                c.duration = 0.18
                saindo.forEach { $0.animator().alphaValue = 0 }
            }, completionHandler: { saindo.forEach { $0.orderOut(nil) } })
        }
    }
}
