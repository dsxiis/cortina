import AppKit
import ApplicationServices

// Quando um ícone entra na barra, o MenuBarAgent redimensiona a janela dele no mesmo instante. Ouvir esse aviso
// põe a vigia em ação na hora: esperar o timer de 2 s deixava o ícone do vão à mostra por uns 2 s antes do conserto.
// Os avisos de valor (relógio, pílulas) chegam aos montes e não dizem nada sobre a ordem: ficam de fora.
final class VigiaDoAgente {
    private static let id = "com.apple.MenuBarAgent"
    private static let avisos = [kAXResizedNotification, kAXMovedNotification, kAXCreatedNotification, kAXWindowCreatedNotification]

    private let aviso: () -> Void
    private var pid: pid_t = 0
    private var observador: AXObserver?
    private var espera: DispatchWorkItem?

    init(aviso: @escaping () -> Void) { self.aviso = aviso }

    // Chamada de tempos em tempos: acha o MenuBarAgent, e refaz o observador se ele reabriu (pid novo).
    func conferir() {
        guard Itens.podeLer else { return }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.id).first else { return parar() }
        if app.processIdentifier != pid || observador == nil { montar(app.processIdentifier) } else { janelas() }
    }

    private func parar() {
        if let o = observador { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .commonModes) }
        observador = nil
        pid = 0
    }

    private func montar(_ novo: pid_t) {
        parar()
        var o: AXObserver?
        let retorno: AXObserverCallback = { _, _, nome, ref in
            guard let ref else { return }
            Unmanaged<VigiaDoAgente>.fromOpaque(ref).takeUnretainedValue().chegou(nome as String)
        }
        guard AXObserverCreate(novo, retorno, &o) == .success, let o else { return }
        observador = o
        pid = novo
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .commonModes)
        registrar("vigia do MenuBarAgent \(novo)")
        janelas()
    }

    // No app e em cada janela dele. Registrar de novo o que já está registrado é inofensivo.
    private func janelas() {
        guard let o = observador else { return }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        let ref = Unmanaged.passUnretained(self).toOpaque()
        for n in Self.avisos { AXObserverAddNotification(o, app, n as CFString, ref) }
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &v) == .success, let lista = v as? [AXUIElement] else { return }
        for j in lista { for n in Self.avisos { AXObserverAddNotification(o, j, n as CFString, ref) } }
    }

    // Avisos seguidos viram um só, 0,15 s depois do último.
    private func chegou(_ nome: String) {
        if nome == kAXWindowCreatedNotification || nome == kAXCreatedNotification { janelas() }
        espera?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.aviso() }
        espera = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: w)
    }
}
