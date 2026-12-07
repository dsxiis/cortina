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
        // Os ícones, com o quadro dentro do trecho.
        var icones: [(NSImage, NSRect)] = []
    }

    private var paineis: [NSPanel] = []
    var ativo: Bool { !paineis.isEmpty }

    // `entrando`: os ícones crescem e aparecem, do mais perto da setinha para longe.
    // Senão, encolhem e somem, do mais longe para perto.
    func mostrar(_ cenas: [Cena], entrando: Bool) {
        tirar(depois: 0, devagar: false)
        for cena in cenas {
            let p = NSPanel(contentRect: cena.quadro, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            // Acima da barra e abaixo dos menus que abrirem nela.
            p.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
            p.isOpaque = true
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
            let ordem = entrando ? cena.icones.sorted { $0.1.midX > $1.1.midX } : cena.icones.sorted { $0.1.midX < $1.1.midX }
            for (i, (img, q)) in ordem.enumerated() {
                let l = CALayer()
                l.frame = q
                l.contents = img.layerContents(forContentsScale: p.backingScaleFactor)
                l.contentsScale = p.backingScaleFactor
                l.contentsGravity = .resize
                camada.addSublayer(l)
                animar(l, entrando: entrando, atraso: 0.03 * Double(i))
            }
            p.contentView = raiz
            p.orderFrontRegardless()
            paineis.append(p)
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

    // Quanto tempo as animações de `n` ícones levam para acabar.
    static func duracao(_ n: Int) -> TimeInterval { 0.03 * Double(max(0, n - 1)) + 0.3 }

    func tirar(depois atraso: TimeInterval = 0, devagar: Bool = true) {
        let saindo = paineis
        paineis = []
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
