import Foundation

/// Reads Claude Code's sign-in through macOS's own keychain tool, `/usr/bin/security`.
///
/// Claude Code saves its item with that tool, so the tool is on the item's own list of
/// trusted readers and macOS lets it read without asking. Eevn itself is not on that list
/// for long: Claude Code rewrites the item each time it refreshes the sign-in, which drops an
/// "Always Allow" given to any other app, and a direct read would then ask for the password
/// again.
///
/// The value only ever travels on the tool's standard output, into memory. It is never on a
/// command line, in a log, or in a file. The tool's error output is discarded unread.
///
/// The tool has no "never ask" switch. If it has not answered within `timeout` seconds,
/// macOS is most likely waiting for someone to type a password or click Allow, so Eevn
/// stops it and reports `needsUser`. Any refusal is also `needsUser`; a missing item is
/// `failed`. The caller does not try that item again until Claude Code changes it.
public enum SecurityTool {
    public enum Result: Equatable, Sendable {
        case value(Data)
        case needsUser
        case failed
    }

    public static let path = "/usr/bin/security"
    /// `security` exits with 44 when the item does not exist (errSecItemNotFound).
    static let notFoundStatus: Int32 = 44

    public static func readArguments(account: String) -> [String] {
        ["find-generic-password", "-s", ClaudeCredentials.keychainService, "-a", account, "-w"]
    }

    public static func readClaude(account: String, timeout: TimeInterval = 5) -> Result {
        run(readArguments(account: account), timeout: timeout)
    }

    private final class Box: @unchecked Sendable { var data = Data() }

    /// `input` goes to the tool's standard input (for `security -i`, so a value being saved is
    /// never on a command line); without it the tool reads nothing.
    static func run(_ args: [String], input: Data? = nil, timeout: TimeInterval) -> Result {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let inPipe = Pipe()
        p.standardInput = input == nil ? FileHandle.nullDevice : inPipe
        p.standardError = FileHandle.nullDevice
        let out = Pipe()
        p.standardOutput = out
        let exited = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in exited.signal() }
        do { try p.run() } catch { return .failed }
        if let input {
            inPipe.fileHandleForWriting.write(input)
            try? inPipe.fileHandleForWriting.close()
        }
        let box = Box()
        let drained = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            box.data = out.fileHandleForReading.readDataToEndOfFile()
            drained.signal()
        }
        if exited.wait(timeout: .now() + timeout) == .timedOut {
            p.terminate()
            _ = exited.wait(timeout: .now() + 1)
            _ = drained.wait(timeout: .now() + 1)
            return .needsUser
        }
        _ = drained.wait(timeout: .now() + 1)
        return interpret(status: p.terminationStatus, stdout: box.data)
    }

    static func interpret(status: Int32, stdout: Data) -> Result {
        if status == 0 {
            var d = stdout
            while let last = d.last, last == 0x0A || last == 0x0D { d.removeLast() }
            return d.isEmpty ? .failed : .value(d)
        }
        return status == notFoundStatus ? .failed : .needsUser
    }

    /// `security -w` prints a value that is not plain text as hex. Returns the bytes for an
    /// all-hex value, else nil.
    public static func unhex(_ raw: Data) -> Data? {
        guard let s = String(data: raw, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              s.count >= 2, s.count % 2 == 0, s.allSatisfy(\.isHexDigit) else { return nil }
        var out = Data(capacity: s.count / 2)
        var i = s.startIndex
        while i < s.endIndex {
            let j = s.index(i, offsetBy: 2)
            guard let b = UInt8(s[i..<j], radix: 16) else { return nil }
            out.append(b)
            i = j
        }
        return out
    }
}
