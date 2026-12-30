import Foundation

/// 5.0 beta 8: the servers the tunnel has gone over to by itself («Автовыбор» with the app closed, `AutoStandbys`). The
/// extension keeps them in the group's defaults (`SharedKey.autoMoves`) for two readers. A tunnel started again without the
/// app, from the stored configuration, begins with the last of them. And the app, once it runs, takes that one for its
/// choice and forgets them.
///
/// They hold for a configuration, or for a choice, that is on one of the servers left. Another one has been chosen since:
/// they mean nothing any more.
public struct AutoMoves: Codable, Equatable, Sendable {
    public struct Move: Codable, Equatable, Sendable {
        /// Tags in the configuration.
        public let from: String
        public let to: String
        public let date: Date
        /// The one left did not answer; false: the other is only faster.
        public let silent: Bool

        public init(from: String, to: String, date: Date = Date(), silent: Bool) {
            self.from = from; self.to = to; self.date = date; self.silent = silent
        }
    }

    public private(set) var moves: [Move]
    private static let limit = 12

    public init(_ moves: [Move]) { self.moves = moves }

    public mutating func add(_ move: Move) {
        // One that does not follow from the last is another tunnel's.
        moves = (moves.last?.to == move.from ? moves : []).suffix(Self.limit - 1) + [move]
    }

    /// The configuration beginning with the server in use since; nil: they are of another one.
    public func applied(to config: JSONValue) -> JSONValue? {
        guard let held = AutoStandbys.servers(in: config).first, let last = moves.last, moves.contains(where: { $0.from == held }) else { return nil }
        return AutoStandbys.moved(to: last.to, in: config)
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }
    public static func decode(_ data: Data?) -> AutoMoves? {
        data.flatMap { try? JSONDecoder().decode(AutoMoves.self, from: $0) }.flatMap { $0.moves.isEmpty ? nil : $0 }
    }
}
