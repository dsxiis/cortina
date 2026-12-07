import AppKit
import ApplicationServices
import ScreenCaptureKit

// Um ícone da barra de menu de outro app. Só aparece na lista de acessibilidade enquanto está à mostra:
// escondido, o macOS 27 o tira até de lá. Por isso a foto e a posição vêm da última vez em que esteve na barra.
struct ItemBarra {
    let pid: pid_t
    let nome: String
    let descricao: String
    // Posição entre os ícones do mesmo app, da esquerda para a direita: é o que o reencontra depois.
    let ordem: Int
    // Em pontos, com a origem no canto de cima da tela principal, como a acessibilidade dá.
    let quadro: CGRect
    var imagem: NSImage?
    // Distância do centro do ícone à setinha: a mesma em qualquer tela, porque a barra se repete.
    var antesDaSeta: CGFloat = 0
    // O elemento de acessibilidade guardado com o ícone à mostra. Continua valendo depois que ele some
    // da barra, e apertá-lo abre o menu sem o ícone voltar para a barra.
    var elemento: AXUIElement?

    var icone: NSImage {
        NSRunningApplication(processIdentifier: pid)?.icon ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil)!
    }

    func mesmo(_ outro: ItemBarra) -> Bool {
        pid == outro.pid && ordem == outro.ordem && descricao == outro.descricao
    }
}

enum Itens {
    static var podeLer: Bool { AXIsProcessTrusted() }
    static var podeFotografar: Bool { CGPreflightScreenCaptureAccess() }

    static func pedirLeitura() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    static func pedirFoto() { CGRequestScreenCaptureAccess() }

    // Os que ficam à esquerda da setinha, na mesma tela: os que a Cortina esconde. Pergunta o que há
    // em cada ponto da barra, da setinha para a esquerda; perguntar a cada app aberto levava 2 s.
    static func escondidos(seta: CGRect, tela: CGRect) -> [(AXUIElement, ItemBarra)] {
        let sistema = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(sistema, 0.1)
        let eu = ProcessInfo.processInfo.processIdentifier
        var achados: [(AXUIElement, CGRect, pid_t)] = []
        var x = seta.minX - 3
        var vazios = 0
        while x > tela.minX, vazios < 40 {
            var v: AXUIElement?
            guard AXUIElementCopyElementAtPosition(sistema, Float(x), Float(seta.midY), &v) == .success, let el = v.flatMap(itemDaBarra),
                  let q = quadro(el), q.width > 0 else { x -= 6; vazios += 1; continue }
            var pid: pid_t = 0
            AXUIElementGetPid(el, &pid)
            // Os menus do app da frente (Arquivo, Editar...) marcam onde a barra de ícones acaba.
            if (valor(el, kAXSubroleAttribute) as? String) != "AXMenuExtra" { break }
            if pid != eu, !achados.contains(where: { CFEqual($0.0, el) }) { achados.append((el, q, pid)) }
            vazios = 0
            x = min(x - 6, q.minX - 1)
        }
        achados.sort { $0.1.minX < $1.1.minX }
        var ordem: [pid_t: Int] = [:]
        return achados.map { el, q, pid in
            let i = ordem[pid, default: 0]
            ordem[pid] = i + 1
            let nome = NSRunningApplication(processIdentifier: pid)?.localizedName ?? ""
            return (el, ItemBarra(pid: pid, nome: nome, descricao: valor(el, kAXDescriptionAttribute) as? String ?? "", ordem: i, quadro: q, elemento: el))
        }
    }

    private static func itemDaBarra(_ el: AXUIElement) -> AXUIElement? {
        var atual: AXUIElement? = el
        for _ in 0..<4 {
            guard let a = atual else { return nil }
            if (valor(a, kAXRoleAttribute) as? String) == "AXMenuBarItem" { return a }
            atual = elemento(a, kAXParentAttribute)
        }
        return nil
    }

    // Uma foto só da faixa toda e um recorte por ícone, sem o fundo da barra.
    // `barra`: a faixa da barra de menu naquela tela; o quadro de alguns ícones passa dela.
    // Devolve também se a barra estava escura, para a faixa combinar com ela.
    // A tela num retângulo, em pontos com a origem no topo, como a acessibilidade usa.
    static func foto(de r: CGRect) async -> CGImage? {
        guard podeFotografar else { return nil }
        return try? await SCScreenshotManager.captureImage(in: r)
    }

    static func fotografar(_ itens: [ItemBarra], barra: CGRect) async -> ([ItemBarra], Bool?) {
        guard let primeiro = itens.first, podeFotografar else { return (itens, nil) }
        // Folga dos lados: a pílula de alguns ícones do sistema passa do quadro que o macOS informa.
        let uniao = itens.dropFirst().reduce(primeiro.quadro) { $0.union($1.quadro) }.insetBy(dx: -12, dy: 0).intersection(barra)
        guard !uniao.isEmpty, let foto = try? await SCScreenshotManager.captureImage(in: uniao) else { return (itens, nil) }
        let escala = CGFloat(foto.width) / uniao.width
        let fundo = corDoFundo(foto)
        let (px, w, _) = pixels(foto)
        func ehBarra(_ x: Int, _ y0: Int, _ y1: Int) -> Bool {
            guard x >= 0, x < w else { return true }
            var fora = 0
            for y in y0..<y1 where (0..<3).contains(where: { abs(Int(px[(y * w + x) * 4 + $0]) - fundo[$0]) > 40 }) { fora += 1 }
            return fora * 5 < (y1 - y0)
        }
        let escuro = Double(fundo[0] * 299 + fundo[1] * 587 + fundo[2] * 114) / 1000 < 128
        return (itens.map { item in
            var i = item
            let q = i.quadro.intersection(uniao)
            guard !q.isEmpty else { return i }
            var r = CGRect(x: (q.minX - uniao.minX) * escala, y: (q.minY - uniao.minY) * escala,
                           width: q.width * escala, height: q.height * escala).integral
            let y0 = Int(r.minY), y1 = min(Int(r.maxY), foto.height)
            let limite = Int(12 * escala)
            var esq = Int(r.minX), dir = Int(r.maxX) - 1
            for _ in 0..<limite where !ehBarra(esq, y0, y1) { esq -= 1 }
            for _ in 0..<limite where !ehBarra(dir, y0, y1) { dir += 1 }
            r = CGRect(x: CGFloat(max(0, esq - 1)), y: r.minY, width: CGFloat(min(w, dir + 2) - max(0, esq - 1)), height: r.height)
            if let c = foto.cropping(to: r) { i.imagem = semFundo(c, escala: escala, fundoDaBarra: fundo) }
            return i
        }, escuro)
    }

    // A cor mais comum na faixa toda é a da barra: os ícones ocupam bem menos que ela.
    private static func corDoFundo(_ img: CGImage) -> [Int] {
        let (px, w, h) = pixels(img)
        var c: [[Int]] = [[], [], []]
        for i in stride(from: 0, to: w * h, by: 3) { for k in 0..<3 { c[k].append(Int(px[i * 4 + k])) } }
        return c.map { $0.sorted()[$0.count / 2] }
    }

    private static func pixels(_ img: CGImage) -> ([UInt8], Int, Int) {
        let w = img.width, h = img.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        return (px, w, h)
    }

    // O ícone do app do alvo que está agora neste ponto da barra, se estiver.
    static func noPonto(_ p: CGPoint, de alvo: ItemBarra) -> (AXUIElement, CGRect)? {
        let sistema = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(sistema, 0.1)
        var v: AXUIElement?
        guard AXUIElementCopyElementAtPosition(sistema, Float(p.x), Float(p.y), &v) == .success, let el = v.flatMap(itemDaBarra), let q = quadro(el) else { return nil }
        var pid: pid_t = 0
        AXUIElementGetPid(el, &pid)
        guard pid == alvo.pid, (valor(el, kAXDescriptionAttribute) as? String ?? "") == alvo.descricao else { return nil }
        return (el, q)
    }

    // Procura em toda a barra, para quando o ícone mudou de lugar.
    static func elemento(de alvo: ItemBarra, seta: CGRect, tela: CGRect) -> AXUIElement? {
        let lista = escondidos(seta: seta, tela: tela)
        return (lista.first { $0.1.mesmo(alvo) } ?? lista.first { $0.1.pid == alvo.pid && $0.1.descricao == alvo.descricao })?.0
    }

    @discardableResult
    static func apertar(_ el: AXUIElement) -> Bool {
        AXUIElementPerformAction(el, kAXPressAction as CFString) == .success
    }

    // Um clique de mouse de verdade no ícone. O "apertar" da acessibilidade nem sempre faz o mesmo:
    // o Google Drive, por exemplo, abre a janela grande em vez do menu. O ponteiro volta ao lugar.
    // Com o movimento antes e uma pausa entre apertar e soltar: clique instantâneo a barra ignora.
    static func clicar(em p: CGPoint) {
        let antes = CGEvent(source: nil)?.location
        let fonte = CGEventSource(stateID: .hidSystemState)
        DispatchQueue.global(qos: .userInteractive).async {
            for (tipo, pausa) in [(CGEventType.mouseMoved, 40_000), (.leftMouseDown, 70_000), (.leftMouseUp, 120_000)] {
                CGEvent(mouseEventSource: fonte, mouseType: tipo, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
                usleep(useconds_t(pausa))
            }
            if let antes { CGWarpMouseCursorPosition(antes) }
        }
    }

    // MARK: Acessibilidade

    private static func valor(_ el: AXUIElement, _ atributo: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(el, atributo as CFString, &v) == .success ? v : nil
    }

    private static func elemento(_ el: AXUIElement, _ atributo: String) -> AXUIElement? {
        guard let v = valor(el, atributo), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    private static func quadro(_ el: AXUIElement) -> CGRect? {
        guard let p = valor(el, kAXPositionAttribute), let s = valor(el, kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var ponto = CGPoint.zero, tamanho = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &ponto)
        AXValueGetValue(s as! AXValue, .cgSize, &tamanho)
        return CGRect(origin: ponto, size: tamanho)
    }

    // MARK: Fundo

    // A barra é translúcida: o fundo atrás de cada ícone é a cor das bordas do recorte. O que se afasta
    // dessa cor é o desenho, e quanto mais se afasta, mais opaco.
    private static func semFundo(_ img: CGImage, escala: CGFloat, fundoDaBarra: [Int]) -> NSImage {
        var (px, w, h) = pixels(img)
        // O fundo muda um pouco ao longo da barra: vale o das bordas do recorte, mas só onde ela parece barra.
        // Num ícone em pílula colorida, a borda é a pílula, e aí fica a cor da barra toda.
        var borda: [[Int]] = [[], [], []]
        for y in 0..<h { for x in [0, 1, w - 2, w - 1] where x >= 0 && x < w {
            let p = (0..<3).map { Int(px[(y * w + x) * 4 + $0]) }
            if (0..<3).allSatisfy({ abs(p[$0] - fundoDaBarra[$0]) < 40 }) { for c in 0..<3 { borda[c].append(p[c]) } }
        } }
        let fundo = borda[0].count >= h ? borda.map { $0.sorted()[$0.count / 2] } : fundoDaBarra
        var maior = 0
        for i in 0..<(w * h) { maior = max(maior, (0..<3).map { abs(Int(px[i * 4 + $0]) - fundo[$0]) }.max()!) }
        let cheio = Double(min(230, max(100, maior))) * 0.9
        for i in 0..<(w * h) {
            let d = (0..<3).map { abs(Int(px[i * 4 + $0]) - fundo[$0]) }.max()!
            let a = min(1, Double(d) / cheio)
            for c in 0..<3 {
                // Tira o fundo da mistura e guarda a cor já multiplicada pela opacidade.
                let f = a > 0 ? (Double(px[i * 4 + c]) - Double(fundo[c]) * (1 - a)) : 0
                px[i * 4 + c] = UInt8(max(0, min(255, f)))
            }
            px[i * 4 + 3] = UInt8(a * 255)
        }
        let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let saida = ctx.makeImage()!
        return NSImage(cgImage: saida, size: NSSize(width: CGFloat(w) / escala, height: CGFloat(h) / escala))
    }
}
