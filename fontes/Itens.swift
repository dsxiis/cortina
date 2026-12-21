import AppKit
import ApplicationServices
import ScreenCaptureKit

struct Foto {
    let imagem: NSImage
    // Em relação à setinha daquela tela: x a partir da borda esquerda dela. A foto passa um pouco do ícone
    // (a pílula de alguns).
    let lugar: CGRect
    // Tirada com a barra fechada daquela tela em mãos, para recortar o fundo pixel a pixel. Sem ela, o fundo
    // sai com uma cor só, e a foto é tirada de novo no primeiro fechar em que ela houver.
    var limpa = false
}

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
    // Uma foto por tela: na barra da tela que não está em uso, o macOS desenha os ícones mais apagados.
    var fotos: [String: Foto] = [:]
    // Da borda esquerda da setinha à do ícone: se não mudou, as fotos servem.
    var daSeta: CGFloat = 0

    func mesmo(_ outro: ItemBarra) -> Bool {
        pid == outro.pid && ordem == outro.ordem && descricao == outro.descricao
    }
}

// Uma pílula recortada da foto da barra fechada, para andar sozinha na animação (ver `Palco`).
struct Pilula {
    // Já em cápsula, sem o fundo da barra em volta.
    let imagem: CGImage
    // Da borda esquerda da setinha à da pílula (negativo: fica à esquerda dela), e do topo da barra ao topo da pílula.
    let daSeta: CGFloat
    let abaixoDoTopo: CGFloat
    let tamanho: CGSize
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
    static func escondidos(seta: CGRect, tela: CGRect) -> [ItemBarra] {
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
            return ItemBarra(pid: pid, nome: nome, descricao: valor(el, kAXDescriptionAttribute) as? String ?? "", ordem: i, quadro: q)
        }
    }

    // O ícone de outro app logo à esquerda da setinha, se houver. Com a barra fechada, ali só pode estar um
    // espaçador: um ícone ali está à mostra. Pergunta só alguns pontos, para poder conferir a toda hora.
    static func encostado(naEsquerdaDe seta: CGRect) -> String? {
        guard podeLer else { return nil }
        let sistema = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(sistema, 0.1)
        let eu = ProcessInfo.processInfo.processIdentifier
        for dx in stride(from: CGFloat(3), through: 27, by: 6) {
            var v: AXUIElement?
            guard AXUIElementCopyElementAtPosition(sistema, Float(seta.minX - dx), Float(seta.midY), &v) == .success,
                  let el = v.flatMap(itemDaBarra), (valor(el, kAXSubroleAttribute) as? String) == "AXMenuExtra" else { continue }
            var pid: pid_t = 0
            AXUIElementGetPid(el, &pid)
            if pid != eu { return NSRunningApplication(processIdentifier: pid)?.localizedName ?? "pid \(pid)" }
        }
        return nil
    }

    // As Atividades ao Vivo (pílulas do player e do aviso de proteção do macOS 27): `AXMenuBarItem` com subpapel
    // `AXLiveActivity`, filhas das janelas do MenuBarAgent. Não têm chave de ordem: o macOS as põe à esquerda de
    // todos os ícones. Em pontos com a origem no canto de cima da tela principal, da esquerda para a direita.
    static func pilulas() -> [CGRect] {
        guard podeLer, let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first else { return [] }
        let el = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(el, 0.2)
        // Pelo nome: depois de tirar um monitor, o MenuBarAgent segue listando a janela dele, com as mesmas pílulas, e
        // cada uma andava dobrada (21/12). A última janela é a que está em uso.
        var achadas: [String: CGRect] = [:]
        var tela = 0
        func descer(_ e: AXUIElement, _ nivel: Int) {
            if (valor(e, kAXSubroleAttribute) as? String) == "AXLiveActivity" {
                if let q = quadro(e), q.width > 0 { achadas["\(valor(e, kAXIdentifierAttribute) as? String ?? "") \(tela)"] = q }
                return
            }
            guard nivel < 4, let filhos = valor(e, kAXChildrenAttribute) as? [AXUIElement] else { return }
            for f in filhos { descer(f, nivel + 1) }
        }
        for j in (valor(el, kAXWindowsAttribute) as? [AXUIElement]) ?? [] {
            tela = Int(quadro(j)?.minX ?? 0)
            descer(j, 0)
        }
        return achadas.values.sorted { $0.minX < $1.minX }
    }

    // A soma das larguras dos ícones à direita da setinha, até o relógio.
    static func larguraDaDireita(seta: CGRect, tela: CGRect) -> CGFloat {
        let sistema = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(sistema, 0.1)
        var x = seta.maxX + 3, soma: CGFloat = 0
        while x < tela.maxX {
            var v: AXUIElement?
            guard AXUIElementCopyElementAtPosition(sistema, Float(x), Float(seta.midY), &v) == .success, let el = v.flatMap(itemDaBarra),
                  let q = quadro(el), q.maxX > x else { x += 6; continue }
            soma += q.width
            x = q.maxX + 1
        }
        return soma
    }

    static func pilulasSemTravar() async -> [CGRect] {
        await withCheckedContinuation { c in
            DispatchQueue.global(qos: .userInitiated).async { c.resume(returning: pilulas()) }
        }
    }

    // Da foto da barra fechada: as pílulas recortadas, e a foto com o lugar delas coberto pelo fundo da barra ao lado
    // (as duas bordas do trecho, misturadas de uma à outra). Sem foto nova: cada uma acende o aviso de gravação.
    // `faixa`: onde a foto está, em pontos com a origem no topo; `seta`: o x da borda esquerda da setinha quando ela foi tirada.
    // Nil se alguma pílula sai da foto: a barra fica como está.
    static func tirarPilulas(de foto: CGImage, faixa: CGRect, pilulas: [CGRect], seta: CGFloat) -> (limpa: CGImage, pilulas: [Pilula])? {
        let e = CGFloat(foto.width) / faixa.width
        let espaco = foto.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard !pilulas.isEmpty, let ctx = CGContext(data: nil, width: foto.width, height: foto.height, bitsPerComponent: 8, bytesPerRow: 0,
                                                    space: espaco, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let dados = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        ctx.draw(foto, in: CGRect(x: 0, y: 0, width: foto.width, height: foto.height))
        var recortadas: [Pilula] = []
        for r in pilulas {
            let q = CGRect(x: (r.minX - faixa.minX) * e, y: (r.minY - faixa.minY) * e, width: r.width * e, height: r.height * e).integral
            guard q.minX >= 0, q.minY >= 0, q.maxX <= CGFloat(foto.width), q.maxY <= CGFloat(foto.height), let c = foto.cropping(to: q),
                  let cx = CGContext(data: nil, width: c.width, height: c.height, bitsPerComponent: 8, bytesPerRow: 0, space: espaco,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            let caixa = CGRect(x: 0, y: 0, width: c.width, height: c.height)
            cx.addPath(CGPath(roundedRect: caixa, cornerWidth: caixa.height / 2, cornerHeight: caixa.height / 2, transform: nil))
            cx.clip()
            cx.draw(c, in: caixa)
            guard let img = cx.makeImage() else { return nil }
            recortadas.append(Pilula(imagem: img, daSeta: r.minX - seta, abaixoDoTopo: r.minY - faixa.minY, tamanho: r.size))
        }
        // Pílulas juntas (a 40 pt uma da outra ou menos) são um trecho só.
        var grupos: [[CGRect]] = []
        for r in pilulas {
            if let u = grupos.last?.last, r.minX - u.maxX < 40 { grupos[grupos.count - 1].append(r) } else { grupos.append([r]) }
        }
        let linha = ctx.bytesPerRow
        for g in grupos {
            // 5 pt de folga: a pílula tem borda e um pouco de brilho além do quadro.
            let de = Int(((g[0].minX - 5 - faixa.minX) * e).rounded(.down)) - 1
            let ate = Int(((g[g.count - 1].maxX + 5 - faixa.minX) * e).rounded(.up)) + 1
            guard de >= 0, ate < foto.width else { return nil }
            for y in 0..<foto.height {
                let a = y * linha + de * 4, b = y * linha + ate * 4
                for x in (de + 1)..<ate {
                    let t = Double(x - de) / Double(ate - de)
                    for k in 0..<4 { dados[y * linha + x * 4 + k] = UInt8((Double(dados[a + k]) * (1 - t) + Double(dados[b + k]) * t).rounded()) }
                }
            }
        }
        guard let limpa = ctx.makeImage() else { return nil }
        return (limpa, recortadas)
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

    // A tela num retângulo, em pontos com a origem no topo, como a acessibilidade usa.
    static func foto(de r: CGRect) async -> CGImage? {
        guard podeFotografar, temTela else { return nil }
        return try? await SCScreenshotManager.captureImage(in: r)
    }

    // Com a tela apagada (tampa fechada, descanso de tela), o macOS não lista tela nenhuma, e uma foto pedida
    // assim derrubava a Cortina, sem aviso: em 08/12 e 09/12 ela caiu 1 s depois de a tela apagar, à noite.
    private static var temTela: Bool {
        var n: UInt32 = 0
        return CGGetActiveDisplayList(0, nil, &n) == .success && n > 0
    }

    // Onde acabam os menus do app da frente (Arquivo, Editar...), em x, na barra da tela em uso.
    static func fimDosMenus() -> CGFloat? {
        guard podeLer, let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let el = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(el, 0.1)
        guard let barra = elemento(el, kAXMenuBarAttribute), let filhos = valor(barra, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        return filhos.compactMap(quadro).filter { $0.width > 0 }.map(\.maxX).max()
    }

    // Uma foto só da faixa toda e um recorte por ícone, sem o fundo da barra, com o quadro do recorte.
    // `barra`: a faixa da barra de menu naquela tela; o quadro de alguns ícones passa dela.
    // `atras`: a barra fechada desta tela (foto, faixa e onde acabavam os menus, em pontos com a origem no topo).
    // Com ela, o fundo de cada ícone sai pixel a pixel: o papel de parede passa por trás da barra translúcida,
    // e um risco dele atrás de um ícone, com uma cor só de fundo, ficava na foto e não batia com outra tela.
    static func fotografar(_ quadros: [CGRect], barra: CGRect, atras: (foto: CGImage, faixa: CGRect, muro: CGFloat)? = nil) async -> [(NSImage, CGRect, Bool)?] {
        let nada = [(NSImage, CGRect, Bool)?](repeating: nil, count: quadros.count)
        guard let primeiro = quadros.first, podeFotografar else { return nada }
        // Folga dos lados: a pílula de alguns ícones do sistema passa do quadro que o macOS informa.
        let uniao = quadros.dropFirst().reduce(primeiro) { $0.union($1) }.insetBy(dx: -12, dy: 0).intersection(barra)
        guard !uniao.isEmpty, temTela, let foto = try? await SCScreenshotManager.captureImage(in: uniao) else { return nada }
        let escala = CGFloat(foto.width) / uniao.width
        let fundo = corDoFundo(foto)
        let (px, w, _) = pixels(foto)
        func ehBarra(_ x: Int, _ y0: Int, _ y1: Int) -> Bool {
            guard x >= 0, x < w else { return true }
            var fora = 0
            for y in y0..<y1 where (0..<3).contains(where: { abs(Int(px[(y * w + x) * 4 + $0]) - fundo[$0]) > 40 }) { fora += 1 }
            return fora * 5 < (y1 - y0)
        }
        return quadros.map { quadro -> (NSImage, CGRect, Bool)? in
            let q = quadro.intersection(uniao)
            guard !q.isEmpty else { return nil }
            var r = CGRect(x: (q.minX - uniao.minX) * escala, y: (q.minY - uniao.minY) * escala,
                           width: q.width * escala, height: q.height * escala).integral
            let y0 = Int(r.minY), y1 = min(Int(r.maxY), foto.height)
            let limite = Int(12 * escala)
            var esq = Int(r.minX), dir = Int(r.maxX) - 1
            for _ in 0..<limite where !ehBarra(esq, y0, y1) { esq -= 1 }
            for _ in 0..<limite where !ehBarra(dir, y0, y1) { dir += 1 }
            r = CGRect(x: CGFloat(max(0, esq - 1)), y: r.minY, width: CGFloat(min(w, dir + 2) - max(0, esq - 1)), height: r.height)
            guard let c = foto.cropping(to: r) else { return nil }
            let lugar = CGRect(x: uniao.minX + r.minX / escala, y: uniao.minY + r.minY / escala, width: r.width / escala, height: r.height / escala)
            // Com a barra fechada em mãos, a foto conta como limpa mesmo se este ícone caiu fora dela: outra foto
            // não sairia melhor.
            let trecho = atras.flatMap { recorte($0, lugar, escala: escala, w: c.width, h: c.height) }
            return (semFundo(c, escala: escala, fundoDaBarra: fundo, atras: trecho), lugar, atras != nil)
        }
    }

    // O mesmo trecho na barra fechada, do mesmo tamanho em pixels. Nada se ele sai da foto ou cai onde
    // havia menus quando ela foi tirada.
    private static func recorte(_ a: (foto: CGImage, faixa: CGRect, muro: CGFloat), _ lugar: CGRect, escala: CGFloat, w: Int, h: Int) -> [UInt8]? {
        let e = CGFloat(a.foto.width) / a.faixa.width
        guard abs(e - escala) < 0.01, lugar.minX >= a.muro + 2 else { return nil }
        let x = Int(((lugar.minX - a.faixa.minX) * e).rounded()), y = Int(((lugar.minY - a.faixa.minY) * e).rounded())
        guard x >= 0, y >= 0, x + w <= a.foto.width, y + h <= a.foto.height,
              let c = a.foto.cropping(to: CGRect(x: x, y: y, width: w, height: h)), c.width == w, c.height == h else { return nil }
        return pixels(c).0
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
    private static func semFundo(_ img: CGImage, escala: CGFloat, fundoDaBarra: [Int], atras: [UInt8]? = nil) -> NSImage {
        var (px, w, h) = pixels(img)
        if let atras { return semFundo(&px, w, h, escala: escala, atras: atras, barra: fundoDaBarra) }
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
        return imagem(&px, w, h, escala: escala)
    }

    // Com a barra fechada por trás: o fundo de cada pixel é o dela. A barra em uso e a outra mudam um pouco
    // de tom, então antes acerta o tom pelas bordas do recorte, onde não há ícone.
    // Onde o pixel é igual ao fundo, é fundo (o risco do papel de parede some do ícone). Onde não é, a distância
    // até o fundo dele engana: uma pílula roxa sobre um risco azul parece meio transparente e, em outra tela,
    // ficava com uma faixa escura. Ali vale também a distância até a cor da barra (`barra`), a mais opaca das duas.
    private static func semFundo(_ px: inout [UInt8], _ w: Int, _ h: Int, escala: CGFloat, atras: [UInt8], barra: [Int]) -> NSImage {
        var dif: [[Int]] = [[], [], []]
        for y in 0..<h { for x in [0, 1, w - 2, w - 1] where x >= 0 && x < w {
            let i = (y * w + x) * 4
            let d = (0..<3).map { Int(px[i + $0]) - Int(atras[i + $0]) }
            if d.allSatisfy({ abs($0) < 40 }) { for c in 0..<3 { dif[c].append(d[c]) } }
        } }
        let tom = dif[0].count >= h ? dif.map { $0.sorted()[$0.count / 2] } : [0, 0, 0]
        let fundo = { (i: Int, c: Int) in Double(max(0, min(255, Int(atras[i + c]) + tom[c]))) }
        func distancias(_ i: Int) -> (Double, Double) {
            var p = 0.0, u = 0.0
            for c in 0..<3 {
                p = max(p, abs(Double(px[i + c]) - fundo(i, c)))
                u = max(u, abs(Double(px[i + c]) - Double(barra[c])))
            }
            return (p, u)
        }
        var maior = (0.0, 0.0)
        for i in stride(from: 0, to: w * h * 4, by: 4) {
            let d = distancias(i)
            maior = (max(maior.0, d.0), max(maior.1, d.1))
        }
        let cheio = (min(230, max(100, maior.0)) * 0.9, min(230, max(100, maior.1)) * 0.9)
        for i in stride(from: 0, to: w * h * 4, by: 4) {
            let (dp, du) = distancias(i)
            let ap = min(1, dp / cheio.0), au = min(1, du / cheio.1)
            // Até 10 de diferença é fundo; de 30 para cima, desenho.
            let peso = min(1, max(0, (dp - 10) / 20))
            let a = ap + (max(ap, au) - ap) * peso
            for c in 0..<3 { px[i + c] = UInt8(max(0, min(255, a > 0 ? Double(px[i + c]) - fundo(i, c) * (1 - a) : 0))) }
            px[i + 3] = UInt8(a * 255)
        }
        return imagem(&px, w, h, escala: escala)
    }

    private static func imagem(_ px: inout [UInt8], _ w: Int, _ h: Int, escala: CGFloat) -> NSImage {
        let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return NSImage(cgImage: ctx.makeImage()!, size: NSSize(width: CGFloat(w) / escala, height: CGFloat(h) / escala))
    }
}
