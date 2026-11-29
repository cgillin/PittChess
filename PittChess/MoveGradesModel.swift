import Observation
import PittChessCore

/// The grade of each move, filled in when the engine has finished looking at it.
///
/// The grading itself happens in `PittChessCore`'s `MoveGrader`; this only starts it
/// and keeps the answers. Every move is graded: the players' and the bot's.
@Observable
final class MoveGradesModel {
    /// The grades so far, by move index (0 is the first move). A move has no grade
    /// while the engine is still looking at it, or if grading failed.
    private(set) var grades: [Int: Grade] = [:]

    /// Grading in progress, by move index. `@ObservationIgnored` because the screen
    /// doesn't show these, so changing them needn't redraw anything.
    @ObservationIgnored private var gradingTasks: [Int: Task<Void, Never>] = [:]

    /// Nil turns grading off, for previews and tests that don't need it.
    private let grader: MoveGrader?

    init(grader: MoveGrader?) {
        self.grader = grader
    }

    /// Starts grading the move at `index`, which turned `before` into `after`.
    ///
    /// This runs in its own task rather than the view's, so the next move doesn't
    /// cancel it: every move still gets its grade. Only `forgetMoves` cancels it.
    func gradeMove(at index: Int, before: ChessGame, after: ChessGame) {
        guard let grader else { return }
        gradingTasks[index]?.cancel()
        gradingTasks[index] = Task {
            // `try?` turns a failure into nil: if grading fails, the move just has no grade.
            let grade = try? await grader.grade(before: before, after: after)
            // Undo or a new game may have cancelled this while the engine was thinking.
            guard !Task.isCancelled, let grade else { return }
            grades[index] = grade
            gradingTasks[index] = nil
        }
    }

    /// Throws away the grades of the move at `index` and every move after it, and stops
    /// grading them. Called after undo, and with 0 for a new game.
    func forgetMoves(from index: Int) {
        for (movedIndex, task) in gradingTasks where movedIndex >= index {
            task.cancel()
        }
        gradingTasks = gradingTasks.filter { $0.key < index }
        grades = grades.filter { $0.key < index }
    }

    /// Returns once every grading in progress has finished. For tests.
    func waitForGrading() async {
        for task in gradingTasks.values {
            await task.value
        }
    }
}
