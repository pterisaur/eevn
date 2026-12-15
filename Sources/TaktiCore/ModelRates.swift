import Foundation

/// Anthropic's published API prices, in dollars per million tokens, for the local cost scan.
/// Source: platform.claude.com/docs/en/about-claude/pricing, read 2026-12-15.
/// Cache hits on Fable 5.2 and 5.1 are 0.025x the input price, on Opus 5.5 and Sonnet 5.5 0.05x, elsewhere 0.1x.
/// Not modeled: fast mode (2x on Fable 5.2, Opus 5.5 and Opus 5) and US-only inference (1.1x), because the
/// transcripts do not say which was used. A model missing from the table is listed as unpriced, never guessed.
public struct ModelRate: Equatable, Sendable {
    public var input: Double
    public var write5m: Double
    public var write1h: Double
    public var read: Double
    public var output: Double

    public init(input: Double, write5m: Double, write1h: Double, read: Double, output: Double) {
        self.input = input; self.write5m = write5m; self.write1h = write1h; self.read = read; self.output = output
    }

    public func dollars(input i: Double, output o: Double, read r: Double, write5m w5: Double, write1h w1: Double) -> Double {
        (i * input + o * output + r * read + w5 * write5m + w1 * write1h) / 1_000_000
    }
}

public enum ModelRates {
    public static let asOf = "2026-12-15"
    /// Haiku 5.5 charges more once a request's whole prompt (input plus cache reads and writes) passes this many tokens.
    public static let haikuLongPrompt: Double = 100_000

    static func r(_ i: Double, _ w5: Double, _ w1: Double, _ rd: Double, _ o: Double) -> ModelRate {
        ModelRate(input: i, write5m: w5, write1h: w1, read: rd, output: o)
    }

    public static let table: [String: ModelRate] = {
        let fable52 = r(8, 10, 16, 0.20, 40)
        let fable51 = r(10, 12.5, 20, 0.25, 50)
        let fable5 = r(10, 12.5, 20, 1, 50)
        let opus4 = r(5, 6.25, 10, 0.5, 25)
        let opusOld = r(15, 18.75, 30, 1.5, 75)
        let sonnet4 = r(3, 3.75, 6, 0.3, 15)
        return [
            "claude-fable-5-2": fable52, "claude-mythos-5-2": fable52,
            "claude-fable-5-1": fable51, "claude-mythos-5-1": fable51,
            "claude-fable-5": fable5, "claude-mythos-5": fable5,
            "claude-opus-5-5": r(4, 5, 8, 0.20, 20),
            "claude-opus-5": opus4, "claude-opus-4-8": opus4, "claude-opus-4-7": opus4,
            "claude-opus-4-6": opus4, "claude-opus-4-5": opus4,
            "claude-opus-4-1": opusOld, "claude-opus-4": opusOld,
            "claude-sonnet-5-5": r(2, 2.5, 4, 0.10, 10),
            "claude-sonnet-5": r(2, 2.5, 4, 0.2, 10),
            "claude-sonnet-4-6": sonnet4, "claude-sonnet-4-5": sonnet4, "claude-sonnet-4": sonnet4,
            "claude-haiku-5-5": r(0.10, 0.125, 0.20, 0.01, 0.50),
            "claude-haiku-4-5": r(1, 1.25, 2, 0.1, 5),
        ]
    }()

    /// Haiku 5.5 prices for a request whose prompt is over `haikuLongPrompt` tokens.
    public static let haiku55Long = r(0.50, 0.625, 1, 0.05, 2.5)

    /// Strips a trailing date (`-20251101`) or context tag (`[1m]`) so a dated id finds its row.
    public static func normalize(_ model: String) -> String {
        var m = model
        if let b = m.firstIndex(of: "[") { m = String(m[..<b]) }
        if let r = m.range(of: #"-\d{8}$"#, options: .regularExpression) { m.removeSubrange(r) }
        return m
    }

    public static func rate(for model: String, promptTokens: Double) -> ModelRate? {
        let id = normalize(model)
        if id == "claude-haiku-5-5", promptTokens > haikuLongPrompt { return haiku55Long }
        return table[id]
    }
}
