package features

import "../core"

// Puzzle catalog and the HUD run info derived from campaign progress.

// One puzzle: where the formula starts and its screen copy. The goal of a puzzle
// with a `start` is inferred by the engine (see puzzle_goal), never authored.
Puzzle :: struct {
	title:           string,
	goal:            string, // display-only placeholder for entries without a `start`
	rating:          int,
	// Transformation screen copy
	brief:           string, // "Preserve equivalence. …"
	category:        string, // "ALGEBRA"
	start:           string, // "3(x − 4) + 8 = 2x + 17"   (inferred goal: "x = 21")
	objective:       string, // "ISOLATE THE UNKNOWN"
	rule:            string, // "One variable. One value. No extra terms."
	completion_rule: string, // text under "COMPLETION RULE" (cut off in the screenshot)
}

PUZZLES: [20]Puzzle = {
	{
		title           = "THE ART OF ISOLATION",
		brief           = "Preserve equivalence. Transform the formula into its final form.",
		category        = "ALGEBRA",
		start           = "3/2(x − 4) + 8 = 2x + 17",
		objective       = "ISOLATE THE UNKNOWN",
		rule            = "One variable. One value. No extra terms.",
		// The reference screenshot cuts this copy off; placeholder until the design is confirmed.
		completion_rule = "x alone on the left, equal to a number.",
	},
	{
		// Path: Distribute → Combine → Subtract 2x → Add 2 → 3x = 18 → Divide by 3.
		title           = "CLEAR THE COEFFICIENT",
		brief           = "Preserve equivalence. Divide away what binds the unknown.",
		category        = "ALGEBRA",
		start           = "5(x − 1) + 3 = 2x + 16",
		rating          = 2,
		objective       = "ISOLATE THE UNKNOWN",
		rule            = "One variable. One value. No extra terms.",
		completion_rule = "x alone on the left, equal to a number.",
	},
	{
		// Path: Distribute → Combine like terms → Subtract 6 → −x = 5 → Multiply by −1.
		title           = "FLIP THE SIGN",
		brief           = "Preserve equivalence. A negative unknown is not yet free.",
		category        = "ALGEBRA",
		start           = "3(2 − x) + 2x = 11",
		rating          = 2,
		objective       = "ISOLATE THE UNKNOWN",
		rule            = "One variable. One value. No extra terms.",
		completion_rule = "x alone on the left, equal to a number.",
	},
	{title = "MULTIPLICATIVE IDENTITY", goal = "x * 1 = x", rating = 1},
	{title = "DISTRIBUTIVE PROPERTY", goal = "A(B + C) = AB + AC", rating = 1},
	{title = "COMMUTATIVE (ADD)", goal = "A + B = B + A", rating = 3},
	{title = "POWER OF IDENTITY", goal = "1^x = 1", rating = 2},
	{title = "ZERO POWER", goal = "x^0 = 1", rating = 1},
	{title = "LOG OF BASE", goal = "log_a(a) = 1", rating = 3},
	{title = "NEGATIVE POWER", goal = "x^-1 = 1/x", rating = 1},
	{title = "DOUBLE NEGATION", goal = "-(-x) = x", rating = 1},
	{title = "IMPLICATION RULE", goal = "A -> B = !A or B", rating = 1},
	{title = "DE MORGAN'S LAW", goal = "!(A and B) = !A or !B", rating = 1},
	{title = "NEGATIVE NEGATION", goal = "-x - (-x) = 0", rating = 1},
	{title = "IMPLICATION RULE", goal = "A(B + C) = AB + AC", rating = 1},
	{title = "IMPLICATION RULE", goal = "A(B + C) = AB + AC", rating = 1},
	{title = "DE MORGAN'S LAW", goal = "A + B = B + A", rating = 1},
	{title = "DE MORGAN'S LAW", goal = "A + B = B + A", rating = 1},
	{title = "DE MORGAN'S LAW", goal = "2^0 = 1", rating = 1},
	{title = "DE MORGAN'S LAW", goal = "x^2 = 1", rating = 1},
}

FIRST_PUZZLE: Puzzle = PUZZLES[0]

// Text of the puzzle's goal: the engine's target for its start formula ("x = −30"),
// or the authored placeholder when it has none. "" when the start has no single
// solution. The result aliases `buf`.
puzzle_goal :: proc(puzzle: Puzzle, buf: []u8) -> string {
	if puzzle.start == "" { return puzzle.goal }
	start, err := parse_equation(puzzle.start)
	if err != .None { return "" }
	target, ok := infer_target(start)
	if !ok { return "" }
	return format_equation(target, buf)
}

// Build the HUD snapshot from the persisted campaign progress. A run has one
// round per puzzle; unlocked levels mark how far the player has progressed.
// Score and streak are session data and start at zero for a new run.
run_info_for :: proc(progress: core.Progress) -> Run_Info {
	completed := 0
	for i in 0 ..< len(PUZZLES) {
		if i in progress.unlocked {
			completed += 1
		}
	}
	round := clamp(completed + 1, 1, len(PUZZLES))

	return {
		mode         = "ARCANE TRIALS",
		tier         = core.Difficulty.Normal,
		round        = round, // 1-based
		rounds_total = len(PUZZLES),
		score        = 0,
		streak       = 0,
	}
}
