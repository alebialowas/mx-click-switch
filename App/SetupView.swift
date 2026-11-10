// First-run assistant: permission, keyboard, this Mac's channel, the three Macs, shared secret.
import SwiftUI
import AppKit
import CoreGraphics

enum SetupStep: Int, CaseIterable {
    case welcome, permission, keyboard, channel, macs, secret, finish
    var title: String {
        switch self {
        case .welcome: return "Boas-vindas"
        case .permission: return "Permissão"
        case .keyboard: return "Teclado"
        case .channel: return "Canal deste Mac"
        case .macs: return "Os três Macs"
        case .secret: return "Segredo compartilhado"
        case .finish: return "Concluir"
        }
    }
}

@MainActor
final class SetupDraft: ObservableObject {
    @Published var channel: Int
    @Published var names: [String]
    @Published var addresses: [String]
    @Published var secret: String
    @Published var port: UInt16
    @Published var keyboardName: String
    @Published var simulate: Bool
    @Published var startAtLogin = true
    @Published var pasted = ""
    @Published var message = ""
    @Published var devices: [HIDEntry] = []
    @Published var detected: String = ""
    @Published var local: [MacCandidate] = []
    @Published var tailnet: [MacCandidate] = []
    @Published var busy = false

    init(from c: AppConfig?) {
        channel = c?.channel ?? 1
        names = (1...3).map { ch in c?.peers.first { $0.channel == ch }?.name ?? "" }
        addresses = (1...3).map { ch in c?.peers.first { $0.channel == ch }?.address ?? "" }
        secret = c?.secret ?? generateSecret()
        port = c?.port ?? Paths.defaultPort
        keyboardName = c?.keyboardName ?? "MX MCHNCL"
        simulate = c?.simulate ?? true
        if names[channel - 1].isEmpty { names[channel - 1] = Host.current().localizedName ?? "" }
    }

    var config: AppConfig {
        AppConfig(channel: channel,
                  peers: (1...3).map { AppPeer(channel: $0, address: addresses[$0 - 1].trimmingCharacters(in: .whitespaces),
                                               name: names[$0 - 1].isEmpty ? nil : names[$0 - 1]) },
                  secret: secret.trimmingCharacters(in: .whitespacesAndNewlines), port: port,
                  keyboardName: keyboardName.trimmingCharacters(in: .whitespaces), simulate: simulate)
    }
    var shareCode: String {
        let c = config
        return ShareCode(peers: c.peers, secret: c.secret, port: c.port, keyboardName: c.keyboardName).encoded()
    }

    @discardableResult func applyCode(_ text: String) -> Bool {
        guard let code = ShareCode.decode(text) else { message = "Código inválido. Copie de novo no outro Mac, pelo menu Copiar código."; return false }
        for p in code.peers where (1...3).contains(p.channel) {
            addresses[p.channel - 1] = p.address
            names[p.channel - 1] = p.name ?? ""
        }
        secret = code.secret; port = code.port; keyboardName = code.keyboardName
        message = "Código aplicado. Falta só escolher o canal deste Mac."
        return true
    }

    func scanKeyboard() {
        busy = true; message = ""
        let name = keyboardName
        Task.detached {
            let list = Helper.list()
            let current = Helper.currentChannel(name)
            await MainActor.run {
                self.devices = list
                if let current {
                    self.detected = "\(current.product) está no canal \(current.channel) agora (\(current.hosts) canais)."
                    self.channel = current.channel
                } else {
                    self.detected = "Não consegui ler o canal atual. O teclado está conectado a este Mac e a permissão foi dada?"
                }
                self.busy = false
            }
        }
    }

    func scanNetwork() {
        busy = true
        Task.detached {
            let local = Discovery.localAddresses()
            let tailnet = Discovery.tailscaleMacs()
            await MainActor.run {
                self.local = local; self.tailnet = tailnet; self.busy = false
                if self.addresses[self.channel - 1].isEmpty, let best = local.first { self.addresses[self.channel - 1] = best.address }
            }
        }
    }
}

struct SetupView: View {
    @EnvironmentObject var model: AppModel
    @StateObject var draft: SetupDraft
    @State var step: SetupStep

    init(draft: SetupDraft, step: SetupStep) {
        _draft = StateObject(wrappedValue: draft)
        _step = State(initialValue: step)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Passo \(step.rawValue + 1) de \(SetupStep.allCases.count): \(step.title)")
                .font(.caption).foregroundStyle(.secondary)
            content
            Spacer(minLength: 0)
            if !draft.message.isEmpty {
                Text(draft.message).font(.callout).foregroundStyle(.orange)
            }
            HStack {
                if step != .welcome { Button("Voltar") { go(-1) } }
                Spacer()
                if draft.busy { ProgressView().controlSize(.small) }
                if step == .finish {
                    Button("Salvar e ativar") { finish() }.keyboardShortcut(.defaultAction)
                } else {
                    Button("Continuar") { go(1) }.keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(24)
        .frame(width: 580, height: 520)
    }

    func go(_ delta: Int) {
        draft.message = ""
        if delta > 0, let problem = check(step) { draft.message = problem; return }
        if let next = SetupStep(rawValue: step.rawValue + delta) {
            step = next
            if next == .keyboard && draft.devices.isEmpty { draft.scanKeyboard() }
            if next == .macs && draft.local.isEmpty { draft.scanNetwork() }
        }
    }
    func check(_ s: SetupStep) -> String? {
        switch s {
        case .keyboard where draft.keyboardName.trimmingCharacters(in: .whitespaces).isEmpty:
            return "Escolha ou digite o nome do teclado."
        case .macs:
            if let i = draft.addresses.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                return "Falta o endereço do Mac no canal \(i + 1)."
            }
            return nil
        case .secret where draft.secret.trimmingCharacters(in: .whitespacesAndNewlines).utf8.count < 32:
            return "O segredo precisa ter 32 caracteres ou mais. Use Gerar novo ou cole o código do primeiro Mac."
        default: return nil
        }
    }
    func finish() {
        if let error = model.finishSetup(draft.config, startAtLogin: draft.startAtLogin) {
            draft.message = error
        } else {
            model.closeSetup()
            model.alert("Pronto", draft.simulate
                ? "O agente está ativo em modo simulação. Clique no mouse de outro Mac e veja o último evento no menu. Quando estiver tudo certo, desligue o Modo simulação no menu."
                : "O agente está ativo. Clique no mouse de outro Mac para trazer o teclado.")
        }
    }

    @ViewBuilder var content: some View {
        switch step {
        case .welcome: welcome
        case .permission: permission
        case .keyboard: keyboard
        case .channel: channel
        case .macs: macs
        case .secret: secret
        case .finish: finishView
        }
    }

    var welcome: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("MX Click Switch").font(.title2.bold())
            Text("Leva o teclado MX Mechanical para o Mac em que você clicou com o mouse. Instale este app nos três Macs. Cada Mac usa um canal do teclado (1, 2 ou 3).")
            Text("Primeiro Mac: siga os passos e, no fim, copie o código de configuração.")
            Text("Outros Macs: cole aqui o código copiado no primeiro Mac. Depois só falta escolher o canal.")
            TextEditor(text: $draft.pasted)
                .font(.system(.caption, design: .monospaced))
                .frame(height: 70)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
            HStack {
                Button("Colar da área de transferência") {
                    draft.pasted = NSPasteboard.general.string(forType: .string) ?? ""
                }
                Button("Usar este código") {
                    if draft.applyCode(draft.pasted) { step = .permission }
                }.disabled(draft.pasted.isEmpty)
            }
        }
    }

    var permission: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Monitoramento de Entrada").font(.title3.bold())
            Label(model.appPermission ? "Autorizado para o MX Click Switch" : "Ainda não autorizado",
                  systemImage: model.appPermission ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(model.appPermission ? Color.green : Color.orange)
            if model.status?.state == "sem_permissao" {
                Label("O agente também está sem permissão", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            Text("O macOS exige esta permissão para o app perceber os cliques do mouse e falar com o teclado. O app não registra teclas nem o que você digita.")
            VStack(alignment: .leading, spacing: 4) {
                Text("1. Clique em Pedir permissão. Se aparecer um aviso do macOS, clique em Abrir Ajustes.")
                Text("2. Em Monitoramento de Entrada, ligue MX Click Switch e também MXClickSwitch, se aparecer.")
                Text("3. Se o app não estiver na lista, clique em +, abra Aplicativos e escolha MX Click Switch.")
                Text("4. Se o macOS pedir, escolha Sair e Reabrir. Depois clique em Verificar novamente.")
            }.font(.callout)
            HStack {
                Button("Pedir permissão") { model.requestPermission() }
                Button("Abrir Ajustes") { model.openInputMonitoring() }
                Button("Verificar novamente") { model.refresh() }
                Button("Reabrir o app") { model.relaunch() }
            }
            Text("Depois de atualizar ou recompilar o app, pode ser preciso desligar e ligar de novo a permissão.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    var keyboard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Qual é o teclado?").font(.title3.bold())
            Text("Deixe o teclado conectado a este Mac por Bluetooth. O nome costuma aparecer como MX MCHNCL.")
            let names = Helper.keyboardNames(draft.devices)
            if !names.isEmpty {
                Picker("Dispositivos Logitech vistos", selection: $draft.keyboardName) {
                    ForEach(names, id: \.self) { Text($0).tag($0) }
                    if !names.contains(draft.keyboardName) { Text(draft.keyboardName).tag(draft.keyboardName) }
                }
            }
            TextField("Nome do teclado", text: $draft.keyboardName)
            if !draft.detected.isEmpty { Text(draft.detected).font(.callout) }
            if !draft.devices.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(draft.devices) { d in
                            Text("\(d.name)  \(d.transport)  página \(d.page) uso \(d.usage)  \(d.pid)")
                                .font(.system(.caption, design: .monospaced))
                        }
                    }
                }.frame(maxHeight: 110)
            }
            Button("Procurar de novo") { draft.scanKeyboard() }
        }
    }

    var channel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Em qual canal do teclado está este Mac?").font(.title3.bold())
            Text("É a tecla Easy-Switch (1, 2 ou 3) que você usa para conectar o teclado a este Mac. Se o teclado está aqui agora, o canal atual já vem marcado.")
            Picker("Canal deste Mac", selection: $draft.channel) {
                Text("1").tag(1); Text("2").tag(2); Text("3").tag(3)
            }.pickerStyle(.segmented).frame(width: 220)
            if !draft.detected.isEmpty { Text(draft.detected).font(.callout).foregroundStyle(.secondary) }
            TextField("Nome deste Mac", text: $draft.names[draft.channel - 1])
        }
    }

    var macs: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Endereços dos três Macs").font(.title3.bold())
            Text("Use o IP do Tailscale (100.x.x.x), um nome MagicDNS ou o IP da rede de casa. Use os mesmos dados nos três Macs.")
                .font(.callout)
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    Text("Canal").bold(); Text("Nome").bold(); Text("Endereço").bold(); Text("")
                }
                ForEach(0..<3, id: \.self) { i in
                    GridRow {
                        Text(i + 1 == draft.channel ? "\(i + 1) (este)" : "\(i + 1)")
                        TextField("Nome", text: $draft.names[i]).frame(width: 140)
                        TextField("100.x.x.x ou nome", text: $draft.addresses[i]).frame(width: 190)
                        Menu("Escolher") {
                            if !draft.tailnet.isEmpty {
                                Section("Tailscale") {
                                    ForEach(draft.tailnet) { m in
                                        Button("\(m.name)  \(m.address)  \(m.detail)") {
                                            draft.addresses[i] = m.address
                                            if draft.names[i].isEmpty { draft.names[i] = m.name }
                                        }
                                    }
                                }
                            }
                            if i + 1 == draft.channel {
                                Section("Este Mac") {
                                    ForEach(draft.local) { m in
                                        Button("\(m.address)  \(m.detail) (\(m.name))") { draft.addresses[i] = m.address }
                                    }
                                }
                            }
                        }.frame(width: 100)
                    }
                }
            }
            HStack {
                Button("Procurar Macs no Tailscale") { draft.scanNetwork() }
                if draft.tailnet.isEmpty && !draft.busy {
                    Text("Tailscale não encontrado ou sem Macs. Digite os endereços.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Text("A rede precisa permitir UDP na porta \(String(draft.port)) entre os Macs. Se o macOS perguntar sobre rede local ou conexões de entrada, permita.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    var secret: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Segredo compartilhado").font(.title3.bold())
            Text("Os três Macs precisam do mesmo segredo. Ele foi gerado automaticamente. Nos outros Macs, cole o código de configuração em vez de digitar.")
            HStack {
                SecureField("Segredo", text: $draft.secret).font(.system(.body, design: .monospaced))
                Button("Gerar novo") { draft.secret = generateSecret() }
            }
            Text("Código de configuração para os outros Macs").bold()
            Text(draft.shareCode)
                .font(.system(.caption2, design: .monospaced))
                .textSelection(.enabled)
                .lineLimit(4)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary))
            HStack {
                Button("Copiar código") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(draft.shareCode, forType: .string)
                    draft.message = "Código copiado. Envie para você mesmo (Notas, AirDrop) e cole no assistente dos outros Macs."
                }
                Text("Contém o segredo: não publique.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    var finishView: some View {
        let c = draft.config
        return VStack(alignment: .leading, spacing: 12) {
            Text("Tudo pronto para ativar").font(.title3.bold())
            Text("Este Mac: canal \(c.channel), teclado \(c.keyboardName).")
            ForEach(c.peers, id: \.channel) { p in
                Text("Canal \(p.channel): \(p.name ?? "sem nome"), \(p.address)").font(.callout)
            }
            Picker("Modo", selection: $draft.simulate) {
                Text("Simulação: só registra no log, não troca o teclado").tag(true)
                Text("Troca real").tag(false)
            }.pickerStyle(.radioGroup)
            Text("Recomendado: comece em simulação nos três Macs. Use Testar troca no menu para confirmar e depois desligue a simulação.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Mostrar o ícone na barra de menus ao iniciar sessão", isOn: $draft.startAtLogin)
            Text("O agente que troca o teclado inicia sozinho ao entrar na sessão, mesmo com o ícone fechado.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
