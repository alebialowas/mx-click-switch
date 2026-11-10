// Menu bar app: status, on/off, simulation, test switch, setup assistant, log, login item.
import SwiftUI
import AppKit
import ServiceManagement
import CoreGraphics

@main
struct MXClickSwitchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        MenuBarExtra {
            MenuContent().environmentObject(model)
        } label: {
            Image(systemName: model.menuIcon)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in AppModel.shared.launched() }
    }
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var config: AppConfig?
    @Published var status: AgentStatus?
    @Published var enabled = false
    @Published var loginItem = false
    @Published var appPermission = false
    private var timer: Timer?
    private var setupWindow: NSWindow?

    // MARK: Lifecycle

    func launched() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            Task { @MainActor in AppModel.shared.refresh() }
        }
        // Older installs pointed the LaunchAgent at a copy in Application Support: move it to this app.
        if config != nil, LaunchAgent.installed, LaunchAgent.programPath != Paths.agent.path {
            try? LaunchAgent.write()
            LaunchAgent.start()
        } else if config != nil, LaunchAgent.installed, !LaunchAgent.loaded {
            LaunchAgent.start()
        }
        if config?.problem != nil || config == nil { showSetup(step: .welcome) }
        if UpdateSettings.dailyEnabled {
            let last = UpdateSettings.lastCheck ?? .distantPast
            if Date().timeIntervalSince(last) >= 24 * 60 * 60 {
                lookForUpdates(manual: false)
            }
        }
    }

    func refresh() {
        config = AppConfig.load()
        status = AgentStatus.load()
        enabled = LaunchAgent.installed
        loginItem = SMAppService.mainApp.status == .enabled
        appPermission = CGPreflightListenEventAccess()
    }

    // MARK: Status texts

    var agentAlive: Bool { status?.alive ?? false }
    var menuIcon: String {
        if config == nil || status?.state == "sem_permissao" { return "keyboard.badge.exclamationmark" }
        if !enabled || !agentAlive { return "keyboard" }
        return status?.keyboardHere == true ? "keyboard.fill" : "keyboard.badge.ellipsis"
    }
    var keyboardLine: String {
        guard agentAlive, let here = status?.keyboardHere else { return "Teclado: estado desconhecido" }
        return here ? "Teclado: conectado a este Mac" : "Teclado: em outro Mac"
    }
    var agentLine: String {
        guard config != nil else { return "Agente: falta configurar" }
        if status?.state == "sem_permissao" { return "Agente: sem permissão de Monitoramento de Entrada" }
        if !enabled { return "Agente: desligado" }
        if !agentAlive { return "Agente: iniciando ou parado" }
        let mode = (config?.simulate ?? true) ? "simulação" : "troca real"
        return "Agente: ativo, \(mode), canal \(config?.channel ?? 0)"
    }
    var lastEventLine: String {
        guard let text = status?.lastEvent, let at = status?.lastEventAt else { return "Último evento: nenhum" }
        let time = Date(timeIntervalSince1970: at).formatted(date: .omitted, time: .standard)
        let short = text.count > 70 ? String(text.prefix(70)) + "…" : text
        return "Último evento (\(time)): \(short)"
    }
    func peerLabel(_ channel: Int) -> String {
        guard let peer = config?.peers.first(where: { $0.channel == channel }) else { return "" }
        let name = peer.name?.isEmpty == false ? peer.name! : peer.address
        return " (\(name))"
    }

    // MARK: Actions

    func setEnabled(_ on: Bool) {
        if on {
            guard config?.problem == nil, config != nil else { showSetup(step: .welcome); return }
            do { try LaunchAgent.write() } catch { alert("Não foi possível ativar", "\(error)"); return }
            let r = LaunchAgent.start()
            if r.status != 0 { alert("O agente não iniciou", r.output) }
        } else {
            LaunchAgent.remove()
        }
        refresh()
    }

    func setSimulate(_ on: Bool) {
        guard var c = config else { return }
        if !on {
            let ok = confirm("Ativar a troca real?",
                             "Um clique no mouse de outro Mac vai mover o teclado para ele. Faça antes o Testar troca para confirmar que funciona.",
                             button: "Ativar troca real")
            if !ok { return }
        }
        c.simulate = on
        do { try c.save() } catch { alert("Não foi possível salvar", "\(error)"); return }
        if LaunchAgent.loaded { LaunchAgent.restart() }
        refresh()
    }

    func testSwitch(_ channel: Int) {
        guard let c = config else { return }
        let ok = confirm("Enviar o teclado para o canal \(channel)?",
                         "O teclado precisa estar conectado a este Mac, e o Mac do canal \(channel) precisa estar ligado. Para voltar, use a tecla \(c.channel) do teclado.",
                         button: "Trocar agora")
        guard ok else { return }
        let name = c.keyboardName
        Task.detached {
            let r = Helper.testSwitch(to: channel, keyboardName: name)
            await MainActor.run {
                if r.status == 0 {
                    self.alert("Comando enviado", "Confira se o teclado digita no Mac do canal \(channel).\n\n" + r.output.suffix(800))
                } else if r.output.contains("No Logitech device") {
                    self.alert("Teclado não encontrado", "O teclado não está conectado a este Mac agora, ou falta a permissão de Monitoramento de Entrada.\n\n" + r.output.suffix(800))
                } else {
                    self.alert("A troca falhou (código \(r.status))", String(r.output.suffix(1200)))
                }
            }
        }
    }

    func copyShareCode() {
        guard let c = config else { return }
        let code = ShareCode(peers: c.peers, secret: c.secret, port: c.port, keyboardName: c.keyboardName).encoded()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        alert("Código copiado", "Cole este código no assistente dos outros Macs. Ele contém o segredo compartilhado: envie só para você mesmo.")
    }

    func openLog() {
        if !FileManager.default.fileExists(atPath: Paths.log.path) {
            try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
            _ = FileManager.default.createFile(atPath: Paths.log.path, contents: nil)
        }
        NSWorkspace.shared.open(Paths.log)
    }

    func openInputMonitoring() {
        if let url = URL(string: Paths.inputMonitoringSettings) { NSWorkspace.shared.open(url) }
    }

    func requestPermission() {
        _ = CGRequestListenEventAccess()
        // The agent is a separate executable: let it register in the list too.
        Task.detached { _ = run(Paths.agent.path, ["--permission"], timeout: 10) }
        openInputMonitoring()
    }

    func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-n", Paths.bundle.path]
        try? p.run()
        NSApp.terminate(nil)
    }

    func setLoginItem(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            alert("Não foi possível alterar", "Confira em Ajustes > Geral > Itens de Início.\n\n\(error.localizedDescription)")
        }
        refresh()
    }

    var dailyUpdateCheck: Bool { UpdateSettings.dailyEnabled }
    func setDailyUpdateCheck(_ on: Bool) { UpdateSettings.dailyEnabled = on }

    func lookForUpdates(manual: Bool) {
        Task {
            let result = await UpdateCheck.inspect()
            await MainActor.run { self.handleUpdate(result, manual: manual) }
        }
    }

    func handleUpdate(_ result: UpdateOutcome, manual: Bool) {
        switch result {
        case .upToDate(let installed):
            if manual { alert("Você já está atualizado", "A versão instalada é \(installed).") }
        case .available(let version, let page, let pkg):
            offerUpdate(version: version, page: page, pkg: pkg)
        case .privateOrUnauthorized:
            if manual {
                alert("Não dá para consultar o GitHub daqui",
                      "O repositório alebialowas/mx-click-switch é privado, então o app não consegue ler as versões sem um token. Vou abrir a página de versões no navegador; entre na sua conta do GitHub para ver e baixar a mais recente. Rode o instalador por cima: a configuração é mantida.")
                NSWorkspace.shared.open(UpdateCheck.releasesPage)
            }
        case .failed(let message):
            if manual {
                alert("Não foi possível procurar atualizações",
                      "\(message)\n\nVou abrir a página de versões no navegador.")
                NSWorkspace.shared.open(UpdateCheck.releasesPage)
            }
        }
    }

    func offerUpdate(version: String, page: URL, pkg: GitHubRelease.Asset?) {
        let a = NSAlert()
        a.messageText = "Há uma atualização (\(version))"
        a.informativeText = "A versão instalada é \(AppVersion.installed). O instalador substitui o app e preserva a configuração. Com a assinatura ad-hoc, o macOS pode pedir de novo o Monitoramento de Entrada depois da atualização."
        if pkg != nil { a.addButton(withTitle: "Baixar instalador") }
        a.addButton(withTitle: "Abrir página da versão")
        a.addButton(withTitle: "Depois")
        NSApp.activate(ignoringOtherApps: true)
        let response = a.runModal()
        let first = NSApplication.ModalResponse.alertFirstButtonReturn
        if pkg != nil, response == first {
            downloadAndOpen(pkg!)
        } else if response == first || (pkg != nil && response == .alertSecondButtonReturn) {
            NSWorkspace.shared.open(page)
        }
    }

    func downloadAndOpen(_ asset: GitHubRelease.Asset) {
        Task {
            do {
                let file = try await UpdateCheck.downloadPkg(asset)
                await MainActor.run {
                    NSWorkspace.shared.open(file)
                    self.alert("Instalador baixado",
                               "O arquivo foi salvo em \(file.path). O Instalador do macOS deve abrir; confirme a instalação. Não há instalação silenciosa.")
                }
            } catch {
                await MainActor.run {
                    self.alert("Não foi possível baixar o instalador",
                               "\(error.localizedDescription)\n\nVou abrir a página da versão no navegador.")
                    NSWorkspace.shared.open(UpdateCheck.releasesPage)
                }
            }
        }
    }

    func uninstall() {
        let a = NSAlert()
        a.messageText = "Desinstalar o MX Click Switch?"
        a.informativeText = "Para o agente, remove o início automático e move o app para o Lixo."
        a.addButton(withTitle: "Desinstalar")
        a.addButton(withTitle: "Cancelar")
        let wipe = NSButton(checkboxWithTitle: "Apagar também a configuração e os logs", target: nil, action: nil)
        a.accessoryView = wipe
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn else { return }
        LaunchAgent.remove()
        try? SMAppService.mainApp.unregister()
        if wipe.state == .on { try? FileManager.default.removeItem(at: Paths.support) }
        NSWorkspace.shared.recycle([Paths.bundle]) { _, error in
            Task { @MainActor in
                if error != nil {
                    self.alert("Remova o app manualmente",
                               "O agente foi desligado. Arraste MX Click Switch de Aplicativos para o Lixo (o Finder pode pedir sua senha). Depois, se quiser, remova o app de Monitoramento de Entrada.")
                }
                NSApp.terminate(nil)
            }
        }
    }

    // MARK: Setup window

    func showSetup(step: SetupStep) {
        let view = SetupView(draft: SetupDraft(from: config), step: step).environmentObject(self)
        if let w = setupWindow {
            w.contentViewController = NSHostingController(rootView: view)
        } else {
            let w = NSWindow(contentViewController: NSHostingController(rootView: view))
            w.title = "Configurar MX Click Switch"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            setupWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        setupWindow?.makeKeyAndOrderFront(nil)
    }
    func closeSetup() { setupWindow?.close() }

    // Saves the assistant's result and starts the agent.
    func finishSetup(_ c: AppConfig, startAtLogin: Bool) -> String? {
        if let problem = c.problem { return problem }
        do {
            try c.save()
            try LaunchAgent.write()
        } catch { return "Não foi possível salvar: \(error.localizedDescription)" }
        let r = LaunchAgent.start()
        if r.status != 0 { return "Configuração salva, mas o agente não iniciou:\n\(r.output)" }
        if startAtLogin != (SMAppService.mainApp.status == .enabled) { setLoginItem(startAtLogin) }
        refresh()
        return nil
    }

    // MARK: Dialogs

    func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }
    func confirm(_ title: String, _ text: String, button: String) -> Bool {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.addButton(withTitle: button)
        a.addButton(withTitle: "Cancelar")
        NSApp.activate(ignoringOtherApps: true)
        return a.runModal() == .alertFirstButtonReturn
    }
}

struct MenuContent: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Text(model.keyboardLine)
        Text(model.agentLine)
        Text(model.lastEventLine)
        Divider()
        Toggle("Troca automática ligada", isOn: Binding(get: { model.enabled }, set: { model.setEnabled($0) }))
            .disabled(model.config == nil)
        Toggle("Modo simulação (só registra, não troca)",
               isOn: Binding(get: { model.config?.simulate ?? true }, set: { model.setSimulate($0) }))
            .disabled(model.config == nil)
        Menu("Testar troca") {
            ForEach(1...3, id: \.self) { channel in
                Button("Enviar teclado para o canal \(channel)\(model.peerLabel(channel))") { model.testSwitch(channel) }
                    .disabled(channel == model.config?.channel)
            }
        }
        .disabled(model.config == nil)
        Divider()
        Button("Assistente de configuração…") { model.showSetup(step: .welcome) }
        Button(model.appPermission ? "Permissões (autorizado)…" : "Permissões (falta autorizar)…") {
            model.showSetup(step: .permission)
        }
        Button("Copiar código para os outros Macs") { model.copyShareCode() }
            .disabled(model.config == nil)
        Button("Abrir log") { model.openLog() }
        Toggle("Abrir ao iniciar sessão", isOn: Binding(get: { model.loginItem }, set: { model.setLoginItem($0) }))
        Divider()
        Button("Procurar atualizações…") { model.lookForUpdates(manual: true) }
        Toggle("Verificar atualizações automaticamente",
               isOn: Binding(get: { model.dailyUpdateCheck }, set: { model.setDailyUpdateCheck($0) }))
        Divider()
        Button("Desinstalar…") { model.uninstall() }
        Button("Fechar o ícone (o agente continua)") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
