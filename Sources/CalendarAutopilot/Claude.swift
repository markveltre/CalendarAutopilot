import Foundation

/// Runs Claude Code (`claude -p`) headless and reads its answer.
enum Claude {
    static let calendarTool = "mcp__claude_ai_Google_Calendar__"

    static func binary(_ preferred: String? = nil) -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [preferred, "\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
        return candidates.compactMap { $0 }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        env["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        env.removeValue(forKey: "CA_HOME")
        return env
    }

    /// Runs a program and returns (exit code, stdout, stderr). Kills it after `timeout` seconds.
    @discardableResult
    static func shell(_ exe: String, _ args: [String], cwd: URL? = nil, timeout: TimeInterval = 240,
                      input: Data? = nil) -> (Int32, String, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        p.environment = environment
        if let cwd { p.currentDirectoryURL = cwd }
        let out = Pipe(), err = Pipe(), inp = Pipe()
        p.standardOutput = out
        p.standardError = err
        p.standardInput = input == nil ? FileHandle.nullDevice : inp
        var outData = Data(), errData = Data()
        let group = DispatchGroup()
        group.enter(); group.enter()
        DispatchQueue.global().async { outData = out.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        DispatchQueue.global().async { errData = err.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        do { try p.run() } catch { return (-1, "", error.localizedDescription) }
        if let input { inp.fileHandleForWriting.write(input); try? inp.fileHandleForWriting.close() }
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        p.waitUntilExit()
        killer.cancel()
        group.wait()
        return (p.terminationStatus, String(decoding: outData, as: UTF8.self), String(decoding: errData, as: UTF8.self))
    }

    /// Asks Claude and returns the JSON object in its answer.
    static func json(_ prompt: String, tools: [String], cwd: URL, model: String = "sonnet",
                     claude: String? = nil, timeout: TimeInterval = 240) throws -> [String: Any] {
        guard let bin = binary(claude) else { throw CAError("Claude Code isn't installed. Open Set Up Calendars… from the menu bar icon.") }
        var args = ["-p", prompt, "--model", model, "--output-format", "json"]
        if !tools.isEmpty { args += ["--allowedTools", tools.joined(separator: ",")] }
        let (_, out, err) = shell(bin, args, cwd: cwd, timeout: timeout)
        guard let wrapper = try? JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any],
              let result = wrapper["result"] as? String else {
            let msg = (err.isEmpty ? out : err).trimmingCharacters(in: .whitespacesAndNewlines)
            if msg.lowercased().contains("log in") || msg.lowercased().contains("login") || msg.contains("auth") {
                throw CAError("Claude isn't signed in. Open Set Up Calendars… from the menu bar icon to sign in again.")
            }
            throw CAError(msg.isEmpty ? "Claude didn't respond. Check your internet connection and try again." : String(msg.suffix(400)))
        }
        guard let start = result.firstIndex(of: "{"), let end = result.lastIndex(of: "}"),
              let obj = try? JSONSerialization.jsonObject(with: Data(result[start...end].utf8)) as? [String: Any] else {
            throw CAError(String(result.suffix(400)))
        }
        return obj
    }

    /// (signed in at all, signed in with a Claude.ai plan)
    static func authStatus(claude: String? = nil) -> (Bool, Bool) {
        guard let bin = binary(claude) else { return (false, false) }
        let (_, out, _) = shell(bin, ["auth", "status", "--json"], timeout: 30)
        guard let s = try? JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any] else { return (false, false) }
        let logged = s["loggedIn"] as? Bool ?? false
        return (logged, logged && (s["authMethod"] as? String) == "claude.ai")
    }
}
