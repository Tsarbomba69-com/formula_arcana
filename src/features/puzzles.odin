package features

import "../algebra"
import "../core"

// Puzzle catalog, the categories it is grouped into, and the HUD run info
// derived from campaign progress.

// Category tabs, in display order.
Category :: enum {
	Algebra,
	Arithmetic,
	Logic,
	Physics,
}

// What a category's start formulas look like.
Goal_Form :: enum {
	Equation, // "3(x − 4) + 8 = 2x + 17" → "x = 21"
	Expression, // "2 + 3 × 4" → "14"
	Formula, // "¬(p ∧ q)" → an authored goal, "¬p ∨ ¬q" (LOGIC; played by Logic_Workspace)
}

// A category's own completion rules and goal-panel copy. Every puzzle in the
// category shares them. The goal is inferred by the engine, except for the
// .Formula form, whose puzzles author theirs (goal_is_authored).
Category_Info :: struct {
	name:            string, // tab label: "ALGEBRA"
	goal_form:       Goal_Form,
	objective:       string, // "ISOLATE THE UNKNOWN"
	rule:            string, // "One variable. One value. No extra terms."
	completion_rule: string, // text under "COMPLETION RULE"
}

CATEGORIES := [Category]Category_Info {
	.Algebra = {
		name = "ALGEBRA",
		goal_form = .Equation,
		objective = "ISOLATE THE UNKNOWN",
		rule = "One variable. One value. No extra terms.",
		completion_rule = "x alone on the left, equal to a number.",
	},
	.Arithmetic = {
		name = "ARITHMETIC",
		goal_form = .Expression,
		objective = "EVALUATE THE EXPRESSION",
		rule = "Products before sums. No operations left.",
		completion_rule = "A single number, nothing else.",
	},
	.Logic = {
		name = "LOGIC",
		goal_form = .Formula,
		objective = "REWRITE TO THE GOAL",
		rule = "Only laws of logic. The meaning never changes.",
		completion_rule = "The formula reads exactly as the goal.",
	},
	.Physics = {
		name = "PHYSICS",
		goal_form = .Equation,
		objective = "COMING SOON",
		rule = "Solving for one of many unknowns is not in the codex yet.",
		completion_rule = "",
	},
}

// The category a move kind belongs to. Puzzles draw on moves from several
// categories (an algebra puzzle still combines constants), so the move cards
// name it and the gameplay tabs filter by it.
//   ARITHMETIC: rules that hold for plain numbers.
//   ALGEBRA:    rules about the unknown or balancing an equation.
move_category :: proc(kind: algebra.Move_Kind) -> Category {
	switch kind {
	case .Multiply_Constants, .Combine_Constants, .Distribute, .Commute, .Associate:
		return .Arithmetic
	case .Combine_Like_Terms,
		 .Add_To_Both,
		 .Subtract_From_Both,
		 .Divide_Both,
		 .Multiply_Both,
		 .Apply_Function,
		 .Swap_Sides:
		return .Algebra
	}
	return .Algebra
}

// One puzzle: its category, where the formula starts, and its flavour text.
// ALGEBRA and ARITHMETIC infer the goal from `start` (puzzle_goal); LOGIC
// writes it down. Every puzzle states its par: the moves a shortest solution
// takes (for an inferred goal, of the moves the screen offers), checked
// against the solver by the tests.
Puzzle :: struct {
	title:    string,
	category: Category,
	start:    string, // "3(x − 4) + 8 = 2x + 17"   (inferred goal: "x = 21")
	goal:     string, // authored goal, canonical ("¬p ∨ ¬q"); "" when inferred
	par:      int, // moves in a shortest solution
	rating:   int,
	brief:    string, // "Preserve equivalence. …"
}

// Grouped by category, in tab order. Indices are stable ids (Go_Gameplay,
// Progress.unlocked), so append within a category only at the end of the list
// until puzzle data moves out of code.
PUZZLES := [?]Puzzle {
	// ---- ALGEBRA ----
	// Pars come from the solver over the moves the screen offers, and were
	// cross-checked with an independent search over the tiles' move lists.
	{
		title = "THE ART OF ISOLATION",
		category = .Algebra,
		start = "3/2(x − 4) + 8 = 2x + 17",
		par = 5,
		rating = 2,
		brief = "Preserve equivalence. Transform the formula into its final form.",
	},
	{
		title = "FIRST BALANCE",
		category = .Algebra,
		start = "x + 7 = 12",
		par = 1,
		rating = 1,
		brief = "Preserve equivalence. What you do to one side, do to the other.",
	},
	{
		// Path: Distribute → Combine → Subtract 2x → Add 2 → 3x = 18 → Divide by 3.
		title    = "CLEAR THE COEFFICIENT",
		category = .Algebra,
		start    = "5(x − 1) + 3 = 2x + 16",
		par      = 5,
		rating   = 2,
		brief    = "Preserve equivalence. Divide away what binds the unknown.",
	},
	{
		title = "UNKNOWNS ON BOTH SIDES",
		category = .Algebra,
		start = "4x − 3 = 2x + 9",
		par = 3,
		rating = 2,
		brief = "Preserve equivalence. Gather the unknown on one side.",
	},
	{
		// Path: Distribute → Combine like terms → Subtract 6 → −x = 5 → Multiply by −1.
		title    = "FLIP THE SIGN",
		category = .Algebra,
		start    = "3(2 − x) + 2x = 11",
		par      = 4,
		rating   = 2,
		brief    = "Preserve equivalence. A negative unknown is not yet free.",
	},
	{
		title = "THE NEGATIVE DIVISOR",
		category = .Algebra,
		start = "2(x + 3) = 5x − 6",
		par = 4,
		rating = 3,
		brief = "Preserve equivalence. Even a negative coefficient can be divided away.",
	},
	// ---- ARITHMETIC ----
	{
		title = "ORDER OF OPERATIONS",
		category = .Arithmetic,
		start = "2 + 3 × 4",
		par = 2,
		rating = 1,
		brief = "Products bind tighter than sums.",
	},
	{
		title = "TWO PRODUCTS",
		category = .Arithmetic,
		start = "3 × 4 − 2 × 5",
		par = 3,
		rating = 1,
		brief = "Evaluate every product before you subtract.",
	},
	{
		title = "OPEN THE BRACKETS",
		category = .Arithmetic,
		start = "3(4 − 1) + 2",
		par = 2,
		rating = 2,
		brief = "A multiplier reaches every term inside its brackets.",
	},
	{
		title = "COMMON GROUND",
		category = .Arithmetic,
		start = "1/2 + 3/4",
		par = 1,
		rating = 2,
		brief = "Fractions combine exactly.",
	},
	{
		title = "HALF MEASURES",
		category = .Arithmetic,
		start = "6 − 2 × 1/2",
		par = 2,
		rating = 3,
		brief = "A product with a fraction is still a product.",
	},
	// ---- LOGIC ----
	// In teaching order, rating never dropping. Pars come from the solver, and
	// were cross-checked with an independent model of the laws.
	{
		category = .Logic,
		title    = "THE MIRROR OF NEGATION",
		start    = "¬(p ∧ q)",
		goal     = "¬p ∨ ¬q",
		par      = 1, // De Morgan
		rating   = 1,
		brief    = "A negation passes through brackets, and turns ∧ into ∨.",
	},
	{
		category = .Logic,
		title    = "IF, THEN, OR",
		start    = "p → q",
		goal     = "¬p ∨ q",
		par      = 1, // implication
		rating   = 1,
		brief    = "An implication only fails when its premise holds and its conclusion does not.",
	},
	{
		category = .Logic,
		title    = "THE EXCLUDED MIDDLE",
		start    = "q ∧ (p ∨ ¬p)",
		goal     = "q",
		par      = 2, // complement, identity
		rating   = 1,
		brief    = "Something is either true or not. What is always true adds nothing.",
	},
	{
		category = .Logic,
		title    = "THE BROKEN PROMISE",
		start    = "¬(p → q)",
		goal     = "p ∧ ¬q",
		par      = 3, // implication, De Morgan, double negation
		rating   = 2,
		brief    = "When does a promise break? The premise came true, and the conclusion did not.",
	},
	{
		category = .Logic,
		title    = "TWO-WAY STREET",
		start    = "p ↔ q",
		goal     = "(¬p ∨ q) ∧ (¬q ∨ p)",
		par      = 3, // biconditional, implication twice
		rating   = 2,
		brief    = "An equivalence is an implication in each direction.",
	},
	{
		category = .Logic,
		title    = "ABSORPTION",
		start    = "p ∧ ¬(¬p ∧ q)",
		goal     = "p",
		par      = 3, // De Morgan, double negation, absorption
		rating   = 3,
		brief    = "Push the negation inward, and see what p swallows.",
	},
	{
		category = .Logic,
		title    = "DISJUNCTIVE SYLLOGISM",
		start    = "(p ∨ q) ∧ ¬p",
		goal     = "¬p ∧ q",
		par      = 6, // commute, distribute, commute twice, complement, identity
		rating   = 3,
		brief    = "Either p or q, and not p. Then what is left?",
	},
}

FIRST_PUZZLE: Puzzle = PUZZLES[0]

// Parses a start formula in the given form (equation or expression). A
// .Formula start is boolean logic, not algebra: always .Unexpected_Character.
parse_start :: proc(text: string, form: Goal_Form) -> (algebra.Equation, algebra.Parse_Error) {
	if form == .Formula { return {}, .Unexpected_Character }
	if form == .Expression { return algebra.parse_expression(text) }
	return algebra.parse_equation(text)
}

// The longest solution an ALGEBRA or ARITHMETIC puzzle may need: every
// shipped puzzle is solvable within it (the bound its par and hints search).
ALGEBRA_MAX_MOVES :: 12

// Parses the start formula in its category's form.
parse_puzzle_start :: proc(puzzle: Puzzle) -> (algebra.Equation, algebra.Parse_Error) {
	return parse_start(puzzle.start, CATEGORIES[puzzle.category].goal_form)
}

// Text of the puzzle's goal: as authored for a .Formula puzzle ("¬p ∨ ¬q"),
// otherwise as inferred by the engine ("x = −30", "14"). "" when the start
// does not parse or has no single solution. May alias `buf`.
puzzle_goal :: proc(puzzle: Puzzle, buf: []u8) -> string {
	if goal_is_authored(puzzle.category) { return puzzle.goal }
	start, err := parse_puzzle_start(puzzle)
	if err != .None { return "" }
	target, ok := algebra.infer_target(start)
	if !ok { return "" }
	return algebra.format_equation(target, buf)
}

// Whether the category's puzzles author their goal (the .Formula form)
// instead of having the engine infer it. Every puzzle states its par.
goal_is_authored :: proc(category: Category) -> bool {
	return CATEGORIES[category].goal_form == .Formula
}

// The category's puzzles: a contiguous run of PUZZLES (the catalog is grouped
// in tab order), so `&puzzles_in(c)[0] - &PUZZLES[0]` is a Go_Gameplay index.
// Empty when the category has none.
puzzles_in :: proc(category: Category) -> []Puzzle {
	first, last := -1, -1
	for puzzle, i in PUZZLES {
		if puzzle.category != category { continue }
		if first < 0 { first = i }
		last = i
	}
	if first < 0 { return nil }
	return PUZZLES[first:last + 1]
}

// Index into PUZZLES of `puzzle`, a slice element of puzzles_in; -1 when it
// is not part of PUZZLES.
puzzle_index :: proc(puzzle: ^Puzzle) -> int {
	for &p, i in PUZZLES {
		if &p == puzzle { return i }
	}
	return -1
}

// True when the category has at least one puzzle (PHYSICS does not yet).
category_has_puzzles :: proc(category: Category) -> bool {
	_, ok := first_puzzle_in(category)
	return ok
}

// Index into PUZZLES of the category's first puzzle.
first_puzzle_in :: proc(category: Category) -> (index: int, ok: bool) {
	for puzzle, i in PUZZLES {
		if puzzle.category == category { return i, true }
	}
	return -1, false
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
