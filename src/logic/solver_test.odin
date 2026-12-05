package logic

import "core:testing"

// Expected solution lengths below were computed by an independent model of
// the 14 laws (a breadth-first search in Python), not worked out by hand.

@(private = "file")
solve_text :: proc(
	t: ^testing.T,
	start, goal: string,
	max_moves: int,
	loc := #caller_location,
) -> Solution {
	return solve(parse_ok(t, start, loc), parse_ok(t, goal, loc), max_moves)
}

// Replays a solution from `start` and checks every move applies and the last
// formula is the goal.
@(private = "package")
expect_replays_to_goal :: proc(
	t: ^testing.T,
	start, goal: Formula,
	s: Solution,
	loc := #caller_location,
) -> bool {
	s := s
	f := start
	for m, i in s.moves[:s.count] {
		result := apply_move(f, m)
		if !testing.expectf(
			t,
			result.error == .None,
			"move %d (%v %v) does not apply: %v",
			i,
			m.rule,
			m.direction,
			result.error,
			loc = loc,
		) {
			return false
		}
		f = result.formula
	}
	return testing.expectf(t, is_solved(f, goal), "the moves do not reach the goal", loc = loc)
}

// ============================================================================
// Feature: finding a shortest solution
//   Rule: the solver returns a sequence of moves that rewrites the start into
//         the goal, and no shorter sequence exists.
// ============================================================================

@(test)
given_a_start_that_is_the_goal_when_solved_then_no_moves_are_needed :: proc(t: ^testing.T) {
	s := solve_text(t, "p ∧ q", "p ∧ q", 8)
	testing.expect_value(t, s.status, Solve_Status.Solved)
	testing.expect_value(t, s.count, 0)
}

@(test)
given_a_one_law_puzzle_when_solved_then_the_solution_is_that_law :: proc(t: ^testing.T) {
	s := solve_text(t, "¬(p ∧ q)", "¬p ∨ ¬q", 8)
	testing.expect_value(t, s.status, Solve_Status.Solved)
	testing.expect_value(t, s.count, 1)
	if s.count == 1 {
		testing.expect_value(t, s.moves[0].rule, Rule.De_Morgan)
		testing.expect_value(t, s.moves[0].direction, Direction.Forward)
	}
}

@(test)
given_puzzles_of_known_length_when_solved_then_the_solution_is_shortest_and_reaches_the_goal :: proc(
	t: ^testing.T,
) {
	cases := []struct {
		start, goal: string,
		shortest:    int,
	} {
		{"q ∧ (p ∨ ¬p)", "q", 2}, // complement, identity
		{"¬(p → q)", "p ∧ ¬q", 3}, // implication, De Morgan, double negation
		{"p ↔ q", "(¬p ∨ q) ∧ (¬q ∨ p)", 3},
		{"p ∧ ¬(¬p ∧ q)", "p", 3}, // De Morgan, double negation, absorption
		{"¬p ∧ (p ∨ q)", "¬p ∧ q", 5},
		{"(p ∨ q) ∧ ¬p", "¬p ∧ q", 6},
	}
	for c in cases {
		start, goal := parse_ok(t, c.start), parse_ok(t, c.goal)
		s := solve(start, goal, 8)
		if !testing.expectf(t, s.status == .Solved, "%s ⟶ %s: %v", c.start, c.goal, s.status) {
			continue
		}
		testing.expectf(
			t,
			s.count == c.shortest,
			"%s ⟶ %s: %d moves, the shortest is %d",
			c.start,
			c.goal,
			s.count,
			c.shortest,
		)
		expect_replays_to_goal(t, start, goal, s)
	}
}

@(test)
given_the_same_puzzle_when_solved_twice_then_the_same_solution_comes_back :: proc(t: ^testing.T) {
	a := solve_text(t, "(p ∨ q) ∧ ¬p", "¬p ∧ q", 8)
	b := solve_text(t, "(p ∨ q) ∧ ¬p", "¬p ∧ q", 8)
	testing.expect_value(t, a.status, Solve_Status.Solved)
	testing.expect(t, a.count == b.count && a.moves == b.moves, "deterministic")
}

// ============================================================================
// Feature: knowing when there is no solution
//   Rule: a goal that means something else is refused without searching;
//         an equivalent goal that no moves reach is reported as such; and a
//         search too large to finish says it gave up, rather than guessing.
// ============================================================================

@(test)
given_a_goal_that_means_something_else_when_solved_then_it_is_not_equivalent :: proc(
	t: ^testing.T,
) {
	s := solve_text(t, "p → q", "q → p", 8)
	testing.expect_value(t, s.status, Solve_Status.Not_Equivalent)
	testing.expect_value(t, s.count, 0)
	testing.expect(t, s.states <= 1, "no search was needed")
}

@(test)
given_an_equivalent_goal_no_move_reaches_when_solved_then_there_is_no_solution :: proc(
	t: ^testing.T,
) {
	// ⊤ and p ∨ ¬p mean the same, but no law can bring a letter in from ⊤:
	// complement only simplifies. The whole space is a handful of formulas.
	s := solve_text(t, "⊤", "p ∨ ¬p", 8)
	testing.expect_value(t, s.status, Solve_Status.No_Solution)
	testing.expect_value(t, s.count, 0)
	// Control: the other way round is one move.
	back := solve_text(t, "p ∨ ¬p", "⊤", 8)
	testing.expect_value(t, back.status, Solve_Status.Solved)
	testing.expect_value(t, back.count, 1)
}

@(test)
given_too_few_moves_allowed_when_solved_then_there_is_no_solution :: proc(t: ^testing.T) {
	// The shortest solution is 3 moves; 2 are not enough.
	s := solve_text(t, "¬(p → q)", "p ∧ ¬q", 2)
	testing.expect_value(t, s.status, Solve_Status.No_Solution)
	// Control: 3 are.
	testing.expect_value(
		t,
		solve_text(t, "¬(p → q)", "p ∧ ¬q", 3).status,
		Solve_Status.Solved,
	)
}

@(test)
given_a_search_too_large_to_finish_when_solved_then_it_reports_the_limit :: proc(t: ^testing.T) {
	// Equivalent (both say "q and not p"), but 9 moves apart: proving there is
	// nothing within 8 takes ~385,000 formulas, past MAX_SEARCH_STATES.
	s := solve_text(t, "(p ∨ q) ∧ ¬p", "¬(¬q ∨ p)", 8)
	testing.expect_value(t, s.status, Solve_Status.Search_Limit)
	testing.expect(t, s.states >= MAX_SEARCH_STATES, "it searched up to the limit")
}

@(test)
given_an_empty_start_or_goal_when_solved_then_it_is_empty :: proc(t: ^testing.T) {
	testing.expect_value(t, solve(Formula{}, parse_ok(t, "p"), 8).status, Solve_Status.Empty)
	testing.expect_value(t, solve(parse_ok(t, "p"), Formula{}, 8).status, Solve_Status.Empty)
	// Control: two real formulas are not empty.
	testing.expect(t, solve(parse_ok(t, "p"), parse_ok(t, "p"), 8).status != .Empty)
}

// ============================================================================
// Feature: solutions to scrambled formulas
//   Rule: if k moves turn a formula into another, the solver finds a way back
//         in at most k moves (it may find a shorter one), and it replays.
// ============================================================================

@(test)
given_a_formula_scrambled_by_random_moves_when_solved_then_a_solution_at_most_that_long_replays :: proc(
	t: ^testing.T,
) {
	r := Rng {
		state = 0x853C49E6748FEA9B,
	}
	solved := 0
	for trial in 0 ..< 40 {
		// Given: a random formula, and the result of up to 3 random moves.
		start: Formula
		start.root = random_node(&r, &start, 3)
		goal := start
		k := 1 + next(&r, 3)
		applied := 0
		for _ in 0 ..< k {
			moves := valid_moves(goal, Formula_Id(next(&r, goal.count)))
			if moves.count == 0 { continue }
			result := apply_move(goal, moves.items[next(&r, moves.count)])
			if result.error != .None { continue }
			goal = result.formula
			applied += 1
		}
		// When: the solver is asked to get from start to that result.
		s := solve(start, goal, applied)
		// Then: it finds a solution no longer than the moves that made it.
		if !testing.expectf(
			t,
			s.status == .Solved && s.count <= applied,
			"trial %d: %v with %d moves after %d were applied",
			trial,
			s.status,
			s.count,
			applied,
		) {
			return
		}
		if !expect_replays_to_goal(t, start, goal, s) { return }
		solved += 1
	}
	testing.expect_value(t, solved, 40)
}

// ============================================================================
// Feature: solutions replay on the caller's own formula
//   Rule: the moves name nodes of the formulas apply_move produces from the
//         start the caller passed in, however its arena is laid out.
// ============================================================================

@(test)
given_a_start_laid_out_differently_from_a_parse_when_solved_then_the_solution_replays_on_it :: proc(
	t: ^testing.T,
) {
	// Given: ¬(p ∧ q) built by hand with its root first, the reverse of the
	// parser's order, so a node id in the parsed copy names a different node
	// here (the parser puts ¬ last, at id 3; here id 3 is p).
	start: Formula
	start.nodes[0] = Not {
		operand = 1,
	}
	start.nodes[1] = Bin {
		op    = .And,
		left  = 3,
		right = 2,
	}
	start.nodes[2] = Var{'q'}
	start.nodes[3] = Var{'p'}
	start.count = 4
	start.root = 0
	goal := parse_ok(t, "¬p ∨ ¬q")
	// When: it is solved.
	s := solve(start, goal, 4)
	// Then: the one De Morgan move names this formula's root, and replays.
	testing.expect_value(t, s.status, Solve_Status.Solved)
	if s.count == 1 { testing.expect_value(t, s.moves[0].at, start.root) }
	expect_replays_to_goal(t, start, goal, s)
}
