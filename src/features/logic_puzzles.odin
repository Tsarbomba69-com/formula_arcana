package features

import "../logic"

// LOGIC puzzles: rewrite a formula into an authored goal with the laws in
// src/logic. Unlike ALGEBRA and ARITHMETIC, the goal is written down, since a
// formula has no single natural "solved form" to infer.
//
// Kept apart from PUZZLES until the gameplay screen can play them: the
// screen reads every PUZZLES start as an equation or an expression.

// Search depth the catalog is checked at: every puzzle must be solvable in at
// most this many moves (logic.solve finds its par).
LOGIC_MAX_MOVES :: 8

Logic_Puzzle :: struct {
	title:  string,
	start:  string, // canonical, as format_formula prints it
	goal:   string, // canonical too; reached exactly, not just equivalently
	par:    int, // moves in a shortest solution (checked against logic.solve)
	rating: int, // 1 ..= 3, never lower than the puzzle before it
	brief:  string,
}

// In teaching order. Pars come from the solver, and were cross-checked with an
// independent model of the laws.
LOGIC_PUZZLES := [?]Logic_Puzzle {
	{
		title  = "THE MIRROR OF NEGATION",
		start  = "¬(p ∧ q)",
		goal   = "¬p ∨ ¬q",
		par    = 1, // De Morgan
		rating = 1,
		brief  = "A negation passes through brackets, and turns ∧ into ∨.",
	},
	{
		title  = "IF, THEN, OR",
		start  = "p → q",
		goal   = "¬p ∨ q",
		par    = 1, // implication
		rating = 1,
		brief  = "An implication only fails when its premise holds and its conclusion does not.",
	},
	{
		title  = "THE EXCLUDED MIDDLE",
		start  = "q ∧ (p ∨ ¬p)",
		goal   = "q",
		par    = 2, // complement, identity
		rating = 1,
		brief  = "Something is either true or not. What is always true adds nothing.",
	},
	{
		title  = "THE BROKEN PROMISE",
		start  = "¬(p → q)",
		goal   = "p ∧ ¬q",
		par    = 3, // implication, De Morgan, double negation
		rating = 2,
		brief  = "When does a promise break? The premise came true, and the conclusion did not.",
	},
	{
		title  = "TWO-WAY STREET",
		start  = "p ↔ q",
		goal   = "(¬p ∨ q) ∧ (¬q ∨ p)",
		par    = 3, // biconditional, implication twice
		rating = 2,
		brief  = "An equivalence is an implication in each direction.",
	},
	{
		title  = "ABSORPTION",
		start  = "p ∧ ¬(¬p ∧ q)",
		goal   = "p",
		par    = 3, // De Morgan, double negation, absorption
		rating = 3,
		brief  = "Push the negation inward, and see what p swallows.",
	},
	{
		title  = "DISJUNCTIVE SYLLOGISM",
		start  = "(p ∨ q) ∧ ¬p",
		goal   = "¬p ∧ q",
		par    = 6, // commute, distribute, commute twice, complement, identity
		rating = 3,
		brief  = "Either p or q, and not p. Then what is left?",
	},
}

// Parses a LOGIC puzzle's start and goal. ok == false if either fails to
// parse (which the catalog tests rule out for every shipped puzzle).
parse_logic_puzzle :: proc(puzzle: Logic_Puzzle) -> (start, goal: logic.Formula, ok: bool) {
	start_err, goal_err: logic.Parse_Error
	start, start_err = logic.parse_formula(puzzle.start)
	goal, goal_err = logic.parse_formula(puzzle.goal)
	if start_err != .None || goal_err != .None { return {}, {}, false }
	return start, goal, true
}
