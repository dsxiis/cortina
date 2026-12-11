import Foundation

// Versão nova no GitHub. A Cortina é compilada no Mac de quem usa, a partir de um clone do repositório: o
// `instalar.sh` grava no app onde está o clone (`CortinaFonte`), e atualizar é rodar o `atualizar.sh` de lá
// (`git pull` e `instalar.sh`).
enum Versao {
    static let pagina = URL(string: "https://github.com/dsxiis/cortina")!

    // O Info.plist do repositório. Para testar, CORTINA_VERSAO_URL aponta para outro.
    private static var endereco: URL {
        ProcessInfo.processInfo.environment["CORTINA_VERSAO_URL"].flatMap(URL.init(string:))
            ?? URL(string: "https://raw.githubusercontent.com/dsxiis/cortina/main/Info.plist")!
    }

    static var atual: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }

    // O clone de onde este app foi instalado, se ainda existe e é um repositório git.
    static var fonte: URL? {
        guard let p = Bundle.main.infoDictionary?["CortinaFonte"] as? String else { return nil }
        let u = URL(fileURLWithPath: p)
        let tem = { FileManager.default.fileExists(atPath: u.appendingPathComponent($0).path) }
        return tem(".git") && tem("atualizar.sh") ? u : nil
    }

    static let registro = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Cortina-atualizar.log")

    // A compilação leva meio minuto sem nada na tela, e quem não vê resposta clica de novo. Um segundo
    // atualizar.sh por cima do primeiro apagava o registro dele e podia esbarrar no git pull em curso.
    private static var rodando: Process?
    static var atualizando: Bool { rodando?.isRunning == true }

    // "1.10.0" é maior que "1.9.2".
    static func maior(_ a: String, _ b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    // Devolve, na fila principal, a versão do GitHub se for mais nova que esta; nil se não for ou sem resposta.
    static func consultar(_ pronto: @escaping (String?) -> Void) {
        var pedido = URLRequest(url: endereco, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        pedido.setValue("Cortina/\(atual)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: pedido) { dados, _, _ in
            let lista = dados.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
            let remota = lista?["CFBundleShortVersionString"] as? String
            DispatchQueue.main.async { pronto(remota.flatMap { maior($0, atual) ? $0 : nil }) }
        }.resume()
    }

    // Roda o `atualizar.sh` do clone, com a saída em ~/Library/Logs. Se der certo, o `instalar.sh` fecha esta
    // Cortina e abre a nova, então `falhou` só é chamado quando algo deu errado, com o fim do registro.
    static func atualizar(_ pasta: URL, falhou: @escaping (String) -> Void) throws {
        guard !atualizando else { return }
        FileManager.default.createFile(atPath: registro.path, contents: nil)
        let saida = try FileHandle(forWritingTo: registro)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = [pasta.appendingPathComponent("atualizar.sh").path]
        p.currentDirectoryURL = pasta
        // Aberta pelo Finder, a Cortina não tem o PATH do Terminal; git e swiftc ficam em /usr/bin.
        var ambiente = ProcessInfo.processInfo.environment
        ambiente["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
        p.environment = ambiente
        p.standardOutput = saida
        p.standardError = saida
        p.terminationHandler = { proc in
            try? saida.close()
            guard proc.terminationStatus != 0 else { return }
            let texto = (try? String(contentsOf: registro, encoding: .utf8)) ?? ""
            let fim = texto.split(separator: "\n").suffix(6).joined(separator: "\n")
            DispatchQueue.main.async { falhou(fim) }
        }
        try p.run()
        rodando = p
    }
}
