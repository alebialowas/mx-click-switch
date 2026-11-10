// Model and system plumbing for the menu bar app. Foundation only, so it can be
// type-checked without AppKit/SwiftUI.
import Foundation
#if canImport(Darwin)
import Darwin
#endif

enum Paths {
    static let label = "local.mxclickswitch.agent"
    static let defaultPort: UInt16 = 45873
    static var home: URL { FileManager.default.homeDirectoryForCurrentUser }
    static var support: URL { home.appendingPathComponent("Library/Application Support/MXClickSwitch", isDirectory: true) }
    static var config: URL { support.appendingPathComponent("config.json") }
    static var status: URL { support.appendingPathComponent("status.json") }
    static var log: URL { support.appendingPathComponent("agent.log") }
    static var launchAgent: URL { home.appendingPathComponent("Library/LaunchAgents/\(label).plist") }
    static var bundle: URL { Bundle.main.bundleURL }
    static var agent: URL { bundle.appendingPathComponent("Contents/MacOS/MXClickSwitch") }
    static var mxswitch: URL { bundle.appendingPathComponent("Contents/Resources/mxswitch") }
    static var mxswitchConf: URL { bundle.appendingPathComponent("Contents/Resources/mxswitch.conf") }
    static let inputMonitoringSettings = "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
}

// Same JSON keys as `Config` in MXClickSwitch.swift.
struct AppPeer: Codable, Equatable {
    var channel: Int
    var address: String
    var name: String?
}
struct AppConfig: Codable, Equatable {
    var channel: Int
    var peers: [AppPeer]
    var secret: String
    var port: UInt16
    var keyboardName: String
    var simulate: Bool

    // Mirrors `validate` in the agent, with messages for the setup assistant.
    var problem: String? {
        if !(1...3).contains(channel) { return "Escolha o canal deste Mac (1, 2 ou 3)." }
        if peers.count != 3 || Set(peers.map(\.channel)) != Set([1, 2, 3]) { return "Preencha os três Macs, um por canal." }
        if let p = peers.first(where: { $0.address.trimmingCharacters(in: .whitespaces).isEmpty || $0.address.contains("PREENCHER") }) {
            return "Falta o endereço do Mac no canal \(p.channel)."
        }
        if secret.utf8.count < 32 { return "O segredo compartilhado precisa ter 32 caracteres ou mais." }
        if port <= 1024 { return "A porta UDP precisa ser maior que 1024." }
        if keyboardName.trimmingCharacters(in: .whitespaces).isEmpty { return "Informe o nome do teclado." }
        return nil
    }

    static func load(_ url: URL = Paths.config) -> AppConfig? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(AppConfig.self, from: data)
    }
    func save(_ url: URL = Paths.config) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

// Everything except this Mac's channel, so the other Macs only paste one code.
struct ShareCode: Codable, Equatable {
    var peers: [AppPeer]
    var secret: String
    var port: UInt16
    var keyboardName: String

    static let prefix = "MXCS1:"
    func encoded() -> String {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(self)) ?? Data()
        return ShareCode.prefix + data.base64EncodedString()
    }
    static func decode(_ text: String) -> ShareCode? {
        let compact = text.components(separatedBy: .whitespacesAndNewlines).joined()
        guard compact.hasPrefix(prefix), let data = Data(base64Encoded: String(compact.dropFirst(prefix.count))),
              let code = try? JSONDecoder().decode(ShareCode.self, from: data),
              code.peers.count == 3, code.secret.utf8.count >= 32 else { return nil }
        return code
    }
}

func generateSecret() -> String {
    var rng = SystemRandomNumberGenerator()   // arc4random on macOS: cryptographically secure
    return (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &rng)) }.joined()
}

// MARK: - Processes

struct RunResult { let status: Int32; let output: String }

func run(_ executable: String, _ arguments: [String], timeout: TimeInterval = 15) -> RunResult {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: executable)
    p.arguments = arguments
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    do { try p.run() } catch { return RunResult(status: -1, output: "\(error)") }
    final class Box: @unchecked Sendable { var data = Data() }
    let box = Box()
    let done = DispatchSemaphore(value: 0)
    // Read concurrently so a chatty helper never blocks on a full pipe.
    DispatchQueue.global().async { box.data = pipe.fileHandleForReading.readDataToEndOfFile(); done.signal() }
    let deadline = Date().addingTimeInterval(timeout)
    while p.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
    if p.isRunning { p.terminate() }
    p.waitUntilExit()
    _ = done.wait(timeout: .now() + 2)
    return RunResult(status: p.terminationStatus, output: String(decoding: box.data, as: UTF8.self))
}

// MARK: - LaunchAgent (agent enabled == plist present and loaded)

enum LaunchAgent {
    static var domain: String { "gui/\(getuid())" }
    static var service: String { "\(domain)/\(Paths.label)" }

    static var installed: Bool { FileManager.default.fileExists(atPath: Paths.launchAgent.path) }
    static var loaded: Bool { run("/bin/launchctl", ["print", service], timeout: 5).status == 0 }
    static var programPath: String? {
        guard let data = try? Data(contentsOf: Paths.launchAgent),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let args = plist["ProgramArguments"] as? [String] else { return nil }
        return args.first
    }

    static func write() throws {
        let plist: [String: Any] = [
            "Label": Paths.label,
            "ProgramArguments": [Paths.agent.path, "--config", Paths.config.path],
            "RunAtLoad": true,
            // Relaunch after a crash or a missing permission; not after a clean exit.
            "KeepAlive": ["SuccessfulExit": false],
            "ThrottleInterval": 10,
            "ProcessType": "Interactive",
            "StandardOutPath": Paths.log.path,
            "StandardErrorPath": Paths.log.path,
        ]
        let fm = FileManager.default
        try fm.createDirectory(at: Paths.launchAgent.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createDirectory(at: Paths.support, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: Paths.launchAgent, options: .atomic)
    }
    @discardableResult static func start() -> RunResult {
        _ = run("/bin/launchctl", ["bootout", service], timeout: 5)
        return run("/bin/launchctl", ["bootstrap", domain, Paths.launchAgent.path], timeout: 10)
    }
    static func restart() { _ = run("/bin/launchctl", ["kickstart", "-k", service], timeout: 10) }
    static func stop() { _ = run("/bin/launchctl", ["bootout", service], timeout: 5) }
    static func remove() {
        stop()
        try? FileManager.default.removeItem(at: Paths.launchAgent)
    }
}

// MARK: - Agent status (written by the agent every 5 s)

struct AgentStatus: Decodable {
    var updated: Double = 0
    var pid: Int32 = 0
    var state: String = ""
    var simulate: Bool?
    var channel: Int?
    var keyboardHere: Bool?
    var keyboard: String?
    var lastEvent: String?
    var lastEventAt: Double?

    static func load() -> AgentStatus? {
        guard let data = try? Data(contentsOf: Paths.status) else { return nil }
        return try? JSONDecoder().decode(AgentStatus.self, from: data)
    }
    var alive: Bool {
        pid > 0 && kill(pid, 0) == 0 && Date().timeIntervalSince1970 - updated < 20
    }
}

// MARK: - mxswitch helper

struct HIDEntry: Identifiable, Equatable {
    var id: String { "\(page)-\(usage)-\(pid)-\(name)" }
    let page: String, usage: String, pid: String, transport: String, name: String
}

enum Helper {
    // `mxswitch --list`: "0xPAGE:0xUSAGE<TAB>in=N<TAB>pid=0xPID<TAB>transport<TAB>name".
    static func parseList(_ output: String) -> [HIDEntry] {
        output.split(separator: "\n").compactMap { line in
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 5 else { return nil }
            let pu = f[0].split(separator: ":").map(String.init)
            return HIDEntry(page: pu.first ?? "", usage: pu.count > 1 ? pu[1] : "",
                            pid: f[2].replacingOccurrences(of: "pid=", with: ""),
                            transport: f[3], name: f[4...].joined(separator: "\t"))
        }
    }
    static func list() -> [HIDEntry] {
        parseList(run(Paths.mxswitch.path, ["--list"], timeout: 10).output)
    }
    // Keyboard names worth offering: distinct product names, MX first.
    static func keyboardNames(_ entries: [HIDEntry]) -> [String] {
        var names: [String] = []
        for e in entries where !names.contains(e.name) && e.name != "(unnamed)" { names.append(e.name) }
        return names.sorted { a, b in
            let ma = a.uppercased().hasPrefix("MX"), mb = b.uppercased().hasPrefix("MX")
            return ma != mb ? ma : a < b
        }
    }
    static func nameArgs(_ keyboardName: String) -> [String] {
        var names: [String] = []
        for n in [keyboardName, "MX MCHNCL", "MX Mechanical"] where !n.isEmpty && !names.contains(n) { names.append(n) }
        return names.flatMap { ["--name", $0] }
    }
    // Current Easy-Switch channel of the keyboard, if it is connected to this Mac.
    static func currentChannel(_ keyboardName: String) -> (channel: Int, hosts: Int, product: String)? {
        let r = run(Paths.mxswitch.path, ["--config", Paths.mxswitchConf.path, "--info", "--json", "--direct"]
                    + nameArgs(keyboardName), timeout: 15)
        return parseInfo(r.output)
    }
    static func parseInfo(_ output: String) -> (channel: Int, hosts: Int, product: String)? {
        guard let start = output.firstIndex(of: "["), let end = output.lastIndex(of: "]"), start < end,
              let data = String(output[start...end]).data(using: .utf8),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let first = list.first, let channel = first["channel"] as? Int else { return nil }
        return (channel, first["hosts"] as? Int ?? 0, first["product"] as? String ?? "")
    }
    static func testSwitch(to channel: Int, keyboardName: String) -> RunResult {
        run(Paths.mxswitch.path, ["--config", Paths.mxswitchConf.path, "--direct", "--verbose"]
            + nameArgs(keyboardName) + [String(channel)], timeout: 15)
    }
}

// MARK: - Network discovery

struct MacCandidate: Identifiable, Equatable {
    var id: String { address }
    let name: String, address: String, detail: String
}

enum Discovery {
    // This Mac's IPv4 addresses; 100.64.0.0/10 is Tailscale.
    static func localAddresses() -> [MacCandidate] {
        var result: [MacCandidate] = []
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [] }
        defer { freeifaddrs(list) }
        for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard let sa = p.pointee.ifa_addr, Int32(sa.pointee.sa_family) == AF_INET else { continue }
            var host = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            var addr = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
            guard inet_ntop(AF_INET, &addr, &host, socklen_t(host.count)) != nil else { continue }
            let ip = String(cString: host)
            let iface = String(cString: p.pointee.ifa_name)
            if ip.hasPrefix("127.") || ip.hasPrefix("169.254.") { continue }
            result.append(MacCandidate(name: iface, address: ip, detail: isTailscale(ip) ? "Tailscale" : "rede local"))
        }
        return result.sorted { isTailscale($0.address) && !isTailscale($1.address) }
    }
    static func isTailscale(_ ip: String) -> Bool {
        let parts = ip.split(separator: ".").compactMap { Int($0) }
        return parts.count == 4 && parts[0] == 100 && (64...127).contains(parts[1])
    }

    static let tailscaleCLIs = ["/Applications/Tailscale.app/Contents/MacOS/Tailscale",
                                "/opt/homebrew/bin/tailscale", "/usr/local/bin/tailscale"]
    // Macs in the tailnet, from `tailscale status --json`. Empty if Tailscale is missing.
    static func tailscaleMacs() -> [MacCandidate] {
        guard let cli = tailscaleCLIs.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return [] }
        return parseTailscale(run(cli, ["status", "--json"], timeout: 10).output)
    }
    static func parseTailscale(_ output: String) -> [MacCandidate] {
        guard let data = output.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        var nodes: [[String: Any]] = []
        if let me = root["Self"] as? [String: Any] { nodes.append(me) }
        if let peers = root["Peer"] as? [String: Any] { nodes += peers.values.compactMap { $0 as? [String: Any] } }
        return nodes.compactMap { n in
            guard (n["OS"] as? String ?? "").lowercased() == "macos",
                  let ip = (n["TailscaleIPs"] as? [String])?.first(where: { $0.contains(".") }) else { return nil }
            let name = n["HostName"] as? String ?? ip
            let online = n["Online"] as? Bool ?? false
            return MacCandidate(name: name, address: ip, detail: online ? "Tailscale, online" : "Tailscale, offline")
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
