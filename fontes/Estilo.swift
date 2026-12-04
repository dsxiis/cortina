import AppKit

// O desenho da setinha. O valor guardado nas preferências é o nome do caso.
// Os estilos seguem os do Hidden Bar (MIT, ver LICENCA-HiddenBar.txt).
enum Estilo: String, CaseIterable {
    case setinha, seta, bolinha, linha, pontos

    var nome: String {
        switch self {
        case .setinha: return texto("Setinha", "Chevron")
        case .seta: return texto("Seta", "Arrow")
        case .bolinha: return texto("Bolinha", "Dot")
        case .linha: return texto("Linha", "Line")
        case .pontos: return texto("Três pontinhos", "Three dots")
        }
    }

    func imagem(escondido: Bool) -> NSImage {
        switch self {
        case .setinha: return simbolo(escondido ? "chevron.left" : "chevron.right", 12, .semibold)
        case .seta: return simbolo(escondido ? "arrow.left" : "arrow.right", 12, .medium)
        case .bolinha: return Estilo.circulo(cheio: escondido)
        case .linha: return Estilo.barra(comprimento: escondido ? 7 : 14)
        case .pontos: return simbolo(escondido ? "ellipsis" : "chevron.right", 12, .semibold)
        }
    }

    // Ocupa o lugar da setinha sem desenhar nada.
    static let vazia = desenho { _ in }

    private func simbolo(_ nome: String, _ tamanho: CGFloat, _ peso: NSFont.Weight) -> NSImage {
        let i = NSImage(systemSymbolName: nome, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: tamanho, weight: peso)) ?? Estilo.vazia
        i.isTemplate = true
        return i
    }

    // O símbolo "circle" do sistema sai cortado em cima e embaixo na barra.
    private static func circulo(cheio: Bool) -> NSImage {
        desenho { r in
            let c = NSBezierPath(ovalIn: NSRect(x: r.midX - 4, y: r.midY - 4, width: 8, height: 8).insetBy(dx: cheio ? 0 : 0.75, dy: cheio ? 0 : 0.75))
            c.lineWidth = 1.5
            cheio ? c.fill() : c.stroke()
        }
    }

    private static func barra(comprimento: CGFloat) -> NSImage {
        desenho { r in
            NSBezierPath(roundedRect: NSRect(x: r.midX - comprimento / 2, y: r.midY - 1, width: comprimento, height: 2), xRadius: 1, yRadius: 1).fill()
        }
    }

    private static func desenho(_ f: @escaping (NSRect) -> Void) -> NSImage {
        let i = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { r in
            NSColor.black.set()
            f(r)
            return true
        }
        i.isTemplate = true
        return i
    }
}
