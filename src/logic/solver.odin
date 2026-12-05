package logic

// Finds a shortest sequence of moves that rewrites one formula into another.
// It checks that LOGIC puzzles can be completed (an equivalent goal is not
// always reachable: the simplifying laws only run Forward) and works out each
// puzzle's par. Later it can drive hints.
//
// The search space grows about five-fold with each move (every subformula can
// always gain ¬¬), so a search is bounded twice: by `max_moves` and by
// MAX_SEARCH_STATES distinct formulas. A typical 6-move puzzle visits a few
// thousand; proving there is no solution within 8 moves can take ~400,000.

MAX_SOLUTION_MOVES :: 16
MAX_SEARCH_STATES :: 100_000 // distinct formulas one search may visit

// Empty comes first, so a zero-value Solution never reads as Solved.
Solve_Status :: enum {
	Empty, // a zero-value start or goal
	Solved, // `moves` rewrites start into goal (none when they are the same)
	Not_Equivalent, // no sequence of moves can exist: the meanings differ
	No_Solution, // every sequence of up to max_moves moves was tried
	Search_Limit, // gave up after MAX_SEARCH_STATES formulas: unknown
}

Solution :: struct {
	status: Solve_Status,
	// When Solved: applied in order with apply_move, each to the formula the
	// previous one produced (so each `at` is a node of that formula), they
	// turn start into a formula that is_solved accepts as the goal.
	moves:  [MAX_SOLUTION_MOVES]Move,
	count:  int,
	states: int, // distinct formulas visited, for tuning search limits
}

// A shortest solution: no sequence of fewer moves reaches the goal. Among
// several shortest ones, the same one is returned every time. `max_moves` is
// clamped to MAX_SOLUTION_MOVES. Equivalence is checked first, so a goal that
// means something else costs no search. Scratch memory comes from `allocator`
// and is freed before returning.
solve :: proc(start, goal: Formula, max_moves: int, allocator := context.allocator) -> Solution {
	// TODO(logic chunk 8): breadth-first search with a visited set.
	return {}
}
