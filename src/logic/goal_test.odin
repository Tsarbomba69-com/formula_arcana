package logic

import "core:testing"

// ============================================================================
// Feature: same formula
//   Rule: two formulas are the same when their trees match (connectives,
//         operands, grouping), wherever their nodes sit in the arena.
// ============================================================================

@(test)
given_two_parses_of_one_formula_when_compared_then_they_are_the_same :: proc(t: ^testing.T) {
	testing.expect(t, same_formula(parse_ok(t, "¬(p ∧ q)"), parse_ok(t, "~(p & q)")))
	testing.expect(t, same_formula(parse_ok(t, "(p ∧ q) ∧ r"), parse_ok(t, "p ∧ q ∧ r")))
}

@(test)
given_equivalent_but_different_formulas_when_compared_then_they_are_not_the_same :: proc(
	t: ^testing.T,
) {
	testing.expect(t, !same_formula(parse_ok(t, "p ∧ q"), parse_ok(t, "q ∧ p")))
	testing.expect(t, !same_formula(parse_ok(t, "p ∧ (q ∧ r)"), parse_ok(t, "p ∧ q ∧ r")))
	testing.expect(t, !same_formula(parse_ok(t, "¬¬p"), parse_ok(t, "p")))
	// Control: each is the same as itself.
	testing.expect(t, same_formula(parse_ok(t, "q ∧ p"), parse_ok(t, "q ∧ p")))
}

@(test)
given_the_same_tree_in_a_different_arena_order_when_compared_then_it_is_the_same :: proc(
	t: ^testing.T,
) {
	// Given: p ∧ q built by hand with its nodes in the reverse of parse order.
	f: Formula
	f.nodes[0] = Bin {
		op    = .And,
		left  = 2,
		right = 1,
	}
	f.nodes[1] = Var{'q'}
	f.nodes[2] = Var{'p'}
	f.count = 3
	f.root = 0
	// Then: it is the same formula as the parsed one.
	testing.expect(t, same_formula(f, parse_ok(t, "p ∧ q")))
}

@(test)
given_an_empty_formula_when_compared_then_it_is_not_the_same_as_anything :: proc(t: ^testing.T) {
	testing.expect(t, !same_formula(Formula{}, Formula{}))
	testing.expect(t, !same_formula(Formula{}, parse_ok(t, "p")))
	// Control: p is the same as p.
	testing.expect(t, same_formula(parse_ok(t, "p"), parse_ok(t, "p")))
}

// ============================================================================
// Feature: completing a LOGIC puzzle
//   Rule: the puzzle is solved when the formula IS the goal. Every legal move
//         keeps equivalence, so an equivalent formula is not yet solved.
// ============================================================================

@(test)
given_the_goal_formula_when_checked_then_the_puzzle_is_solved :: proc(t: ^testing.T) {
	goal := parse_ok(t, "¬p ∨ ¬q")
	testing.expect(t, is_solved(parse_ok(t, "¬p ∨ ¬q"), goal))
}

@(test)
given_an_equivalent_formula_of_another_shape_when_checked_then_the_puzzle_is_not_solved :: proc(
	t: ^testing.T,
) {
	goal := parse_ok(t, "¬p ∨ ¬q")
	testing.expect(t, !is_solved(parse_ok(t, "¬(p ∧ q)"), goal), "the start is not the goal")
	testing.expect(t, !is_solved(parse_ok(t, "¬q ∨ ¬p"), goal), "the order matters")
	// Control: the goal itself does solve it.
	testing.expect(t, is_solved(goal, goal))
}

// ============================================================================
// Feature: authoring LOGIC puzzles
//   Rule: a puzzle's start and goal must be different formulas that mean the
//         same thing, so equivalence-keeping moves can get from one to the
//         other and the player has something to do.
// ============================================================================

@(private = "file")
validate :: proc(t: ^testing.T, start, goal: string, loc := #caller_location) -> Puzzle_Error {
	return validate_puzzle(parse_ok(t, start, loc), parse_ok(t, goal, loc))
}

@(test)
given_a_start_and_an_equivalent_goal_when_validated_then_the_puzzle_is_accepted :: proc(
	t: ^testing.T,
) {
	testing.expect_value(t, validate(t, "¬(p ∧ q)", "¬p ∨ ¬q"), Puzzle_Error.None)
	testing.expect_value(t, validate(t, "p → q", "¬q → ¬p"), Puzzle_Error.None)
	// Control: a pair that is not a puzzle is told apart from one that is.
	testing.expect(t, validate(t, "p → q", "q → p") != .None)
}

@(test)
given_a_goal_that_means_something_else_when_validated_then_the_puzzle_is_refused :: proc(
	t: ^testing.T,
) {
	testing.expect_value(t, validate(t, "p → q", "q → p"), Puzzle_Error.Not_Equivalent)
}

@(test)
given_a_start_that_already_is_the_goal_when_validated_then_the_puzzle_is_refused :: proc(
	t: ^testing.T,
) {
	testing.expect_value(t, validate(t, "p ∧ q", "(p ∧ q)"), Puzzle_Error.Already_Solved)
}

@(test)
given_an_empty_start_or_goal_when_validated_then_the_puzzle_is_refused :: proc(t: ^testing.T) {
	testing.expect_value(t, validate_puzzle(Formula{}, parse_ok(t, "p")), Puzzle_Error.Empty)
	testing.expect_value(t, validate_puzzle(parse_ok(t, "p"), Formula{}), Puzzle_Error.Empty)
}
