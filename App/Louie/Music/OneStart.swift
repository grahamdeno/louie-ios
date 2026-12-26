import Foundation

/// Keeps starting, pausing and stopping a recording in order. The latest wish wins, an earlier start is given only a
/// moment to finish, and no start waits forever.
@MainActor
final class OneStart {
    /// Counts every start and every quiet, so a slow start knows when it is no longer wanted.
    private var turn = 0
    private var quietTurn = 0
    /// How the start before this one ended. No start waits for any older one.
    private var last: Outcome?
    private var latest: Task<Void, Never>?
    private final class Outcome { var result: Result<Void, Error>? }

    /// Nothing should sound any more.
    func quiet() { turn += 1; quietTurn = turn; latest?.cancel() }

    /// Throws `CancellationError` once a later start or a quiet has taken over.
    func check(_ mine: Int) throws { if turn != mine { throw CancellationError() } }

    /// Does the work of a start, which gets its turn's number to check. `settle` makes sure a sound that arrives after
    /// it is no longer wanted is quiet.
    func run(limit: Double = 20, patience: Double = 2, settle: @escaping @MainActor () -> Void, _ work: @escaping @MainActor (Int) async throws -> Void) async throws {
        turn += 1
        let mine = turn
        latest?.cancel()
        var waited = 0.0
        while let l = last, l.result == nil, waited < patience {
            try await Task.sleep(for: .milliseconds(20))
            waited += 0.02
            try check(mine)
        }
        let out = Outcome()
        last = out
        latest = Task {
            do { try await work(mine); out.result = .success(()) } catch { out.result = .failure(error) }
            if turn != mine, turn == quietTurn { settle() }
        }
        let end = ContinuousClock.now + .seconds(limit)
        while out.result == nil {
            try await Task.sleep(for: .milliseconds(20))
            try check(mine)
            if ContinuousClock.now > end { throw MusicProblem.slow }
        }
        try check(mine)
        try out.result?.get()
    }
}
