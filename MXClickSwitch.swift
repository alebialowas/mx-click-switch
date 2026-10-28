import Foundation
import CoreGraphics
import IOKit.hid
import CryptoKit
import Darwin

struct Peer: Codable { let channel: Int; let address: String }
struct Config: Codable {
    let channel: Int
    let peers: [Peer]
    let secret: String
    let port: UInt16
    let keyboardName: String
    let simulate: Bool
}
struct Claim: Codable {
    let channel: Int
    let timestamp: Double
    let nonce: String
}
struct Envelope: Codable { let payload: Data; let signature: Data }
enum Failure: Error { case invalid(String) }

func log(_ value: String) {
    print("\(ISO8601DateFormatter().string(from: Date())) \(value)")
    fflush(stdout)
}
func validate(_ c: Config) throws {
    guard (1...3).contains(c.channel), c.peers.count == 3,
          Set(c.peers.map(\.channel)) == Set([1, 2, 3]),
          c.peers.allSatisfy({ !$0.address.isEmpty && !$0.address.contains("PREENCHER") }),
          c.secret.utf8.count >= 32, c.port > 1024, !c.keyboardName.isEmpty else {
        throw Failure.invalid("Preencha os três endereços, canal local, segredo de 32+ caracteres e nome do teclado no config.json.")
    }
}
func signed(_ claim: Claim, secret: String) throws -> Data {
    let payload = try JSONEncoder().encode(claim)
    let mac = HMAC<SHA256>.authenticationCode(for: payload, using: SymmetricKey(data: Data(secret.utf8)))
    return try JSONEncoder().encode(Envelope(payload: payload, signature: Data(mac)))
}
func verified(_ data: Data, secret: String, now: Double) -> Claim? {
    guard data.count <= 2048,
          let e = try? JSONDecoder().decode(Envelope.self, from: data),
          HMAC<SHA256>.isValidAuthenticationCode(e.signature, authenticating: e.payload,
              using: SymmetricKey(data: Data(secret.utf8))),
          let c = try? JSONDecoder().decode(Claim.self, from: e.payload),
          (1...3).contains(c.channel), c.timestamp.isFinite,
          abs(now - c.timestamp) <= 2, UUID(uuidString: c.nonce) != nil else { return nil }
    return c
}
func hasKeyboard(_ name: String) -> Bool {
    let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    IOHIDManagerSetDeviceMatching(manager, nil)
    guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return false }
    return devices.contains {
        let vendor = IOHIDDeviceGetProperty($0, kIOHIDVendorIDKey as CFString) as? Int
        let usage = IOHIDDeviceGetProperty($0, kIOHIDPrimaryUsageKey as CFString) as? Int
        let page = IOHIDDeviceGetProperty($0, kIOHIDPrimaryUsagePageKey as CFString) as? Int
        let product = IOHIDDeviceGetProperty($0, kIOHIDProductKey as CFString) as? String ?? ""
        return vendor == 0x046d && page == 1 && usage == 6 && product.localizedCaseInsensitiveContains(name)
    }
}
// IPv4 literal or DNS/MagicDNS. Names are resolved away from the event-tap thread.
func endpoint(_ host: String, port: UInt16) -> sockaddr_in? {
    var hints = addrinfo()
    hints.ai_family = AF_INET; hints.ai_socktype = SOCK_DGRAM; hints.ai_protocol = IPPROTO_UDP
    var result: UnsafeMutablePointer<addrinfo>?
    guard getaddrinfo(host, String(port), &hints, &result) == 0, let first = result else { return nil }
    defer { freeaddrinfo(result) }
    return first.pointee.ai_addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
}

final class Agent {
    let config: Config
    let helper: URL
    let emptyConfig: URL
    let fd: Int32
    let io = DispatchQueue(label: "mxclick.network")
    let worker = DispatchQueue(label: "mxclick.switch")
    var source: DispatchSourceRead?
    var destinations: [sockaddr_in] = []
    var seen: [String: Double] = [:]
    var latest = -Double.infinity
    var lastLocalClick = -Double.infinity
    var pending: Claim?
    var busy = false
    var tap: CFMachPort?
    init(_ c: Config, helper: URL, emptyConfig: URL) throws {
        config = c; self.helper = helper; self.emptyConfig = emptyConfig
        fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { throw Failure.invalid("Não foi possível criar socket UDP.") }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET); address.sin_port = c.port.bigEndian
        address.sin_addr.s_addr = INADDR_ANY
        let rc = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard rc == 0 else { close(fd); throw Failure.invalid("Porta UDP ocupada ou bloqueada: \(c.port).") }
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
    }
    func resolvePeers() {
        destinations = config.peers.filter { $0.channel != config.channel }.compactMap {
            guard let address = endpoint($0.address, port: config.port) else {
                log("Não foi possível resolver \($0.address)."); return nil
            }
            return address
        }
    }
    func start() throws {
        guard CGPreflightListenEventAccess() else {
            throw Failure.invalid("Autorize MX Click Switch em Ajustes > Privacidade e Segurança > Monitoramento de Entrada e abra novamente.")
        }
        let mask = (CGEventMask(1) << CGEventType.leftMouseDown.rawValue)
            | (CGEventMask(1) << CGEventType.rightMouseDown.rawValue)
            | (CGEventMask(1) << CGEventType.otherMouseDown.rawValue)
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
            options: .listenOnly, eventsOfInterest: mask, callback: { _, type, event, info in
                guard let info else { return Unmanaged.passUnretained(event) }
                let agent = Unmanaged<Agent>.fromOpaque(info).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = agent.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                } else if event.getIntegerValueField(.eventSourceUnixProcessID) == 0 {
                    agent.clicked()
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else { throw Failure.invalid("Não foi possível observar cliques. Verifique Monitoramento de Entrada.") }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: io)
        source?.setEventHandler { [weak self] in self?.receive() }
        source?.resume()
        io.async { self.resolvePeers() }
        // Re-resolve after network/Tailscale changes; no keystrokes or mouse positions are sent.
        let timer = DispatchSource.makeTimerSource(queue: io)
        timer.schedule(deadline: .now() + 30, repeating: 30)
        timer.setEventHandler { self.resolvePeers() }
        timer.resume()
        log("Canal \(config.channel), UDP \(config.port), simulação=\(config.simulate).")
        withExtendedLifetime(timer) { CFRunLoopRun() }
    }
    func clicked() {
        let time = Date().timeIntervalSince1970
        io.async {
            // Coalesce double-clicks; repeated clicking still retries a failed transfer.
            guard time - self.lastLocalClick >= 0.3 else { return }
            self.lastLocalClick = time
            self.latest = max(self.latest, time)
            self.pending = nil
            let claim = Claim(channel: self.config.channel, timestamp: time, nonce: UUID().uuidString)
            guard let data = try? signed(claim, secret: self.config.secret) else { return }
            self.send(data)
            self.io.asyncAfter(deadline: .now() + 0.15) {
                if self.latest == time { self.send(data) }
            }
        }
    }
    func send(_ data: Data) {
        for var dest in destinations {
            let result = data.withUnsafeBytes { bytes in
                withUnsafePointer(to: &dest) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        sendto(fd, bytes.baseAddress, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
            if result < 0 { log("Falha ao enviar aviso UDP: \(errno).") }
        }
    }
    func receive() {
        var bytes = [UInt8](repeating: 0, count: 4096)
        for _ in 0..<64 {
            let n = recv(fd, &bytes, bytes.count, 0)
            if n < 0 { break }
            let now = Date().timeIntervalSince1970
            guard let claim = verified(Data(bytes.prefix(n)), secret: config.secret, now: now),
                  claim.channel != config.channel, seen[claim.nonce] == nil else { continue }
            seen = seen.filter { now - $0.value < 5 }
            seen[claim.nonce] = now
            guard claim.timestamp > latest else { continue }
            latest = claim.timestamp; pending = claim
            processPending()
        }
    }
    func processPending() {
        guard !busy, let claim = pending else { return }
        pending = nil
        guard Date().timeIntervalSince1970 - claim.timestamp < 2 else { return }
        busy = true
        worker.async {
            if hasKeyboard(self.config.keyboardName) {
                if self.config.simulate {
                    log("SIMULAÇÃO: teclado local iria para o canal \(claim.channel).")
                } else {
                    // Run a fixed executable and arguments; never execute a received shell command.
                    let p = Process()
                    p.executableURL = self.helper
                    p.arguments = ["--config", self.emptyConfig.path, "--name", self.config.keyboardName, String(claim.channel)]
                    do {
                        try p.run()
                        let deadline = Date().addingTimeInterval(6)
                        while p.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
                        if p.isRunning { p.terminate() }
                        p.waitUntilExit()
                        log("Pedido canal \(claim.channel), ferramenta retornou \(p.terminationStatus). Confirme a conexão no destino.")
                    } catch { log("Falha ao executar mxswitch: \(error).") }
                }
            }
            self.io.async { self.busy = false; self.processPending() }
        }
    }
}

func selfTest() throws {
    let secret = String(repeating: "a", count: 64)
    let now = Date().timeIntervalSince1970
    let good = Claim(channel: 2, timestamp: now, nonce: UUID().uuidString)
    let data = try signed(good, secret: secret)
    precondition(verified(data, secret: secret, now: now)?.channel == 2)
    precondition(verified(data, secret: "wrong", now: now) == nil)
    precondition(verified(data, secret: secret, now: now + 3) == nil)
    precondition(verified(data, secret: secret, now: now - 3) == nil)
    let invalid = try signed(Claim(channel: 4, timestamp: now, nonce: UUID().uuidString), secret: secret)
    precondition(verified(invalid, secret: secret, now: now) == nil)
    precondition(verified(Data("invalid".utf8), secret: secret, now: now) == nil)
    log("Testes passaram: autenticação, segredo errado, validade temporal, canal inválido e pacote inválido.")
}

func networkSelfTest() throws {
    let receiver = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
    let sender = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
    guard receiver >= 0, sender >= 0 else { throw Failure.invalid("socket falhou") }
    defer { close(receiver); close(sender) }
    var address = endpoint("127.0.0.1", port: 0)!
    let bound = withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            Darwin.bind(receiver, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
    }
    guard bound == 0 else { throw Failure.invalid("bind de teste falhou: \(errno)") }
    var length = socklen_t(MemoryLayout<sockaddr_in>.size)
    let named = withUnsafeMutablePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(receiver, $0, &length) }
    }
    guard named == 0 else { throw Failure.invalid("getsockname falhou") }
    var timeout = timeval(tv_sec: 2, tv_usec: 0)
    _ = setsockopt(receiver, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    let secret = String(repeating: "b", count: 64)
    let now = Date().timeIntervalSince1970
    let data = try signed(Claim(channel: 3, timestamp: now, nonce: UUID().uuidString), secret: secret)
    let sent = data.withUnsafeBytes { bytes in
        withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                sendto(sender, bytes.baseAddress, bytes.count, 0, $0, length)
            }
        }
    }
    guard sent == data.count else { throw Failure.invalid("sendto de teste falhou") }
    var bytes = [UInt8](repeating: 0, count: 2048)
    let n = recv(receiver, &bytes, bytes.count, 0)
    guard n > 0, verified(Data(bytes.prefix(n)), secret: secret, now: Date().timeIntervalSince1970)?.channel == 3 else {
        throw Failure.invalid("Pacote de teste UDP não chegou ou não autenticou")
    }
    log("Teste UDP local passou: envio, recebimento e autenticação do aviso de troca.")
}

do {
    if CommandLine.arguments.contains("--self-test") { try selfTest(); exit(0) }
    if CommandLine.arguments.contains("--network-self-test") { try networkSelfTest(); exit(0) }
    let appRoot = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
    let resources = appRoot.appendingPathComponent("Resources")
    if CommandLine.arguments.contains("--permission") {
        _ = CGRequestListenEventAccess()
        log("Adicione MX Click Switch.app e mxswitch em Monitoramento de Entrada; reinicie o programa depois.")
        exit(0)
    }
    if CommandLine.arguments.contains("--probe") {
        log("Permissão para observar entrada: \(CGPreflightListenEventAccess()).")
        let p = Process(); p.executableURL = resources.appendingPathComponent("mxswitch")
        p.arguments = ["--config", resources.appendingPathComponent("mxswitch.conf").path, "--info", "--name", "MX MCHNCL", "--name", "MX Mechanical"]
        try p.run(); p.waitUntilExit(); exit(p.terminationStatus)
    }
    let configURL = appRoot.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("config.json")
    if CommandLine.arguments.contains("--configure") {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--configure"), args.count == i + 5,
              let channel = Int(args[i+1]) else {
            throw Failure.invalid("Uso: --configure CANAL ENDERECO1 ENDERECO2 ENDERECO3")
        }
        let previous = try JSONDecoder().decode(Config.self, from: Data(contentsOf: configURL))
        let c = Config(channel: channel, peers: (1...3).map { Peer(channel: $0, address: args[i+1+$0]) },
            secret: previous.secret, port: previous.port, keyboardName: previous.keyboardName, simulate: true)
        try validate(c)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(c).write(to: configURL, options: .atomic)
        log("Configuração salva em modo de simulação."); exit(0)
    }
    if CommandLine.arguments.contains("--enable") || CommandLine.arguments.contains("--simulate") {
        let previous = try JSONDecoder().decode(Config.self, from: Data(contentsOf: configURL))
        try validate(previous)
        let c = Config(channel: previous.channel, peers: previous.peers, secret: previous.secret,
            port: previous.port, keyboardName: previous.keyboardName,
            simulate: CommandLine.arguments.contains("--simulate"))
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(c).write(to: configURL, options: .atomic)
        log("Simulação=\(c.simulate). Reinicie o programa se já estiver aberto."); exit(0)
    }
    let config = try JSONDecoder().decode(Config.self, from: Data(contentsOf: configURL))
    try validate(config)
    let agent = try Agent(config, helper: resources.appendingPathComponent("mxswitch"), emptyConfig: resources.appendingPathComponent("mxswitch.conf"))
    try agent.start()
} catch { log("ERRO: \(error)"); exit(1) }
