import AppKit
import ServiceManagement

// A Cortina sempre na barra. Quem a abre com o Mac é um agente do launchd (~/Library/LaunchAgents), que também
// a reabre se ela fechar sem ser por "Sair da Cortina". Até a 1.5.0 era um item de início comum: em 08/12 e
// 09/12 ela caiu à noite e ficou fora da barra até alguém notar.
// Pelo SMAppService, o launchd guarda o hash do app no registro e, a cada instalação, recusava abri-lo
// (EX_CONFIG). Num arquivo comum, como faz o Homebrew, não há isso.
enum Sempre {
    static let rotulo = "local.cortina.sempre"
    static var arquivo: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(rotulo).plist")
    }
    private static var dominio: String { "gui/\(getuid())" }

    static var ligado: Bool { FileManager.default.fileExists(atPath: arquivo.path) }

    // Esta Cortina é a do agente? O launchd põe o rótulo dele em XPC_SERVICE_NAME.
    static var peloAgente: Bool { ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == rotulo }

    @discardableResult
    private static func launchctl(_ args: String...) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    // Pede ao launchd a Cortina do agente (se ela já está aberta, nada muda). Falso se o agente não roda:
    // tirado à mão, ou barrado em Ajustes > Geral > Itens de Início.
    static func chamarAgente() -> Bool {
        if launchctl("kickstart", "\(dominio)/\(rotulo)") == 0 { return true }
        launchctl("bootstrap", dominio, arquivo.path)
        return launchctl("print", "\(dominio)/\(rotulo)") == 0
    }

    // O agente já abre a Cortina dele, que fecha esta: a mais nova fica.
    static func ligar() throws {
        let agente: [String: Any] = [
            "Label": rotulo,
            "ProgramArguments": [Bundle.main.executablePath ?? "/Applications/Cortina.app/Contents/MacOS/Cortina"],
            "RunAtLoad": true,
            // Reabre só se ela não saiu por conta própria: "Sair da Cortina" termina com 0, uma queda não.
            "KeepAlive": ["SuccessfulExit": false],
            "ProcessType": "Interactive",
            // O item "Atualizar" roda o instalar.sh como filho da Cortina, e ele a fecha no meio: sem isto,
            // o launchd levaria o script junto.
            "AbandonProcessGroup": true,
            "LimitLoadToSessionType": "Aqua",
        ]
        try FileManager.default.createDirectory(at: arquivo.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: agente, format: .xml, options: 0).write(to: arquivo)
        guard chamarAgente() else {
            try? FileManager.default.removeItem(at: arquivo)
            throw NSError(domain: rotulo, code: 1, userInfo: [NSLocalizedDescriptionKey:
                texto("O macOS não deixou a Cortina abrir sozinha. Libere em Ajustes > Geral > Itens de Início.",
                      "macOS did not allow Cortina to run at login. Allow it in Settings > General > Login Items.")])
        }
        // Até a 1.5.0, "abrir com o Mac" era o item de início do próprio app. Sai: o agente entrou no lugar.
        if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.unregister() }
    }

    // Tirar o agente fecha a Cortina dele, que é esta: um script à parte tira e abre uma comum, para ela seguir na barra.
    static func desligar() throws {
        try FileManager.default.removeItem(at: arquivo)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "/bin/launchctl bootout \(dominio)/\(rotulo); sleep 1; exec /usr/bin/open -n \"$0\"", Bundle.main.bundlePath]
        try p.run()
    }
}
