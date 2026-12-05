package features

import "../logic"

// LOGIC puzzles: rewrite a formula into an authored goal with the laws in
// src/logic. Unlike ALGEBRA and ARITHMETIC, the goal is written down, since a
// formula has no single natural "solved form" to infer. The puzzles live in
// PUZZLES (puzzles_in(.Logic)); each start and goal is canonical, as
// format_formula prints it, and each par is checked against logic.solve.

// Search depth the catalog is checked at: every puzzle must be solvable in at
// most this many moves (logic.solve finds its par).
LOGIC_MAX_MOVES :: 8

// Each entry: start and goal canonical, as format_formula prints them (the
// goal is reached exactly, not just equivalently); par checked against
// logic.solve; rating 1 ..= 3, never lower than the puzzle before it.
// Parses a LOGIC puzzle's start and goal. ok == false if either fails to
// parse (which the catalog tests rule out for every shipped puzzle).
parse_logic_puzzle :: proc(puzzle: Puzzle) -> (start, goal: logic.Formula, ok: bool) {
	start_err, goal_err: logic.Parse_Error
	start, start_err = logic.parse_formula(puzzle.start)
	goal, goal_err = logic.parse_formula(puzzle.goal)
	if start_err != .None || goal_err != .None { return {}, {}, false }
	return start, goal, true
}
