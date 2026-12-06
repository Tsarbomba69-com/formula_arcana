package algebra

import "core:testing"

// ============================================================================
// Feature: the target state is inferred from the start formula
// ============================================================================

@(test)
given_a_linear_start_when_the_target_is_inferred_then_it_is_x_equals_the_exact_solution :: proc(
	t: ^testing.T,
) {
	Case :: struct {
		start, want: string,
	}
	cases := [?]Case {
		{START, "x = 21"},
		{"3/2(x − 4) + 8 = 2x + 17", "x = −30"},
		{"5(x − 1) + 3 = 2x + 16", "x = 6"},
		{"3(2 − x) + 2x = 11", "x = −5"},
		{"2x + 1 = 8", "x = 7/2"},
		{"17 = 2x + 3", "x = 7"},
		{"y − 1/3 = 1/2", "y = 5/6"},
		{"x = 4", "x = 4"},
	}
	for c in cases {
		target, ok := infer_target(parse_ok(t, c.start))
		testing.expectf(t, ok, "%q: a target should be inferred", c.start)
		if !ok { continue }
		buf: [LABEL_CAP * 2]u8
		got := format_equation(target, buf[:])
		testing.expectf(t, got == c.want, "%q: got %q, want %q", c.start, got, c.want)
	}
}

@(test)
given_a_start_without_a_single_solution_when_the_target_is_inferred_then_none_is_found :: proc(
	t: ^testing.T,
) {
	starts := [?]string {
		"2x + 1 = 2x + 3", // no solution
		"x + 1 = x + 1", // every x
		"3 = 4", // no variable
		"x + y = 3", // two variables
		"x(x + 1) = 2", // not linear
	}
	for start in starts {
		_, ok := infer_target(parse_ok(t, start))
		testing.expectf(t, !ok, "%q: no target expected", start)
	}
}

@(test)
given_an_inferred_target_when_compared_with_is_solved_then_it_is_the_solved_state :: proc(
	t: ^testing.T,
) {
	target, ok := infer_target(parse_ok(t, "3/2(x − 4) + 8 = 2x + 17"))
	if !testing.expect(t, ok) { return }
	testing.expect(t, is_solved(parse_ok(t, "x = −30"), target), "x = −30 solves it")
	testing.expect(t, !is_solved(parse_ok(t, "x = 21"), target), "the old goal does not")
}

// ---- helpers for the search ------------------------------------------------

// Parses an equation, or an expression when there is no "=".
@(private = "file")
parse_start_ok :: proc(t: ^testing.T, src: string, loc := #caller_location) -> Equation {
	for i in 0 ..< len(src) {
		if src[i] == '=' { return parse_ok(t, src, loc) }
	}
	eq, err := parse_expression(src)
	testing.expectf(t, err == .None, "parsing %q failed with %v", src, err, loc = loc)
	return eq
}

@(private = "file")
target_ok :: proc(t: ^testing.T, start: Equation, loc := #caller_location) -> (Equation, bool) {
	target, ok := infer_target(start)
	testing.expect(t, ok, "the start should have a target", loc = loc)
	return target, ok
}

@(private = "file")
solve_text :: proc(
	t: ^testing.T,
	src: string,
	max_moves: int,
	loc := #caller_location,
) -> (
	start, target: Equation,
	s: Solver_Result,
) {
	start = parse_start_ok(t, src, loc)
	ok: bool
	target, ok = target_ok(t, start, loc)
	if !ok { return }
	s = solve(start, target, max_moves)
	return
}

@(private = "file")
player_can :: proc(eq: Equation, m: Move) -> bool {
	moves := player_moves(eq)
	for c in moves.items[:moves.count] {
		if c == m { return true }
	}
	return false
}

// Replays a solution from `start`: every move is one a player can make there,
// applies, and the last equation is solved.
@(private = "file")
expect_replays_to_target :: proc(
	t: ^testing.T,
	src: string,
	start, target: Equation,
	s: Solver_Result,
	loc := #caller_location,
) -> bool {
	s := s
	eq := start
	for m, i in s.moves[:s.count] {
		if !testing.expectf(
			t,
			player_can(eq, m),
			"%q: move %d (%v) is not one a player can make",
			src,
			i,
			m.kind,
			loc = loc,
		) {
			return false
		}
		after, ok := apply_move(eq, m)
		if !testing.expectf(t, ok, "%q: move %d (%v) does not apply", src, i, m.kind, loc = loc) {
			return false
		}
		eq = after
	}
	return testing.expectf(
		t,
		is_solved(eq, target),
		"%q: the moves do not reach the target",
		src,
		loc = loc,
	)
}

// An independent oracle: plain depth-first search over player_moves with no
// deduplication. Only for small depths, it is exponential.
@(private = "file")
reachable_within :: proc(eq, target: Equation, depth: int) -> bool {
	if is_solved(eq, target) { return true }
	if depth == 0 { return false }
	moves := player_moves(eq)
	for m in moves.items[:moves.count] {
		after, ok := apply_move(eq, m)
		if ok && reachable_within(after, target, depth - 1) { return true }
	}
	return false
}

// Puzzle starts across the move kinds and their shortest solution lengths,
// worked out by hand and cross-checked against reachable_within.
@(private = "file")
Known :: struct {
	start:    string,
	shortest: int,
}

@(private = "file")
KNOWN_LENGTHS := [?]Known {
	{"x + 7 = 12", 1}, // subtract 7
	{"2x = 8", 1}, // divide by 2
	{"−x = 5", 1}, // multiply by −1
	{"2 + 3", 1}, // combine
	{"2x + 1 = 8", 2}, // subtract 1, divide by 2
	{"17 = x + 3", 2}, // subtract 3, swap sides (either order)
	{"2 + 3 × 4", 2}, // multiply, combine
	{"1/2 + 3/4", 1}, // combine
	{START, 4}, // distribute, combine, subtract 2x, add 4
}

@(private = "file")
SHIPPED_STARTS := [?]string {
	"3/2(x − 4) + 8 = 2x + 17",
	"x + 7 = 12",
	"5(x − 1) + 3 = 2x + 16",
	"4x − 3 = 2x + 9",
	"3(2 − x) + 2x = 11",
	"2(x + 3) = 5x − 6",
	"2 + 3 × 4",
	"3 × 4 − 2 × 5",
	"3(4 − 1) + 2",
	"1/2 + 3/4",
	"6 − 2 × 1/2",
}

// ============================================================================
// Feature: the moves a player can make
//   Rule: tile_moves is what the screen lists for one tile; player_moves is
//         every move some tile lists, recommended first, each once.
// ============================================================================

@(private = "file")
offered_anywhere :: proc(eq: Equation, m: Move) -> bool {
	tokens := tokenize(eq)
	for i in 0 ..< tokens.count {
		by_tile := tile_moves(eq, i)
		for c in by_tile.items[:by_tile.count] {
			if c == m { return true }
		}
	}
	return false
}

// The starts, plus every equation one player move away from each.
@(private = "file")
for_starts_and_neighbours :: proc(
	t: ^testing.T,
	check: proc(t: ^testing.T, eq: Equation, what: string) -> bool,
) {
	for src in SHIPPED_STARTS {
		eq := parse_start_ok(t, src)
		if !check(t, eq, src) { return }
		moves := player_moves(eq)
		for m in moves.items[:moves.count] {
			after, ok := apply_move(eq, m)
			if !testing.expectf(t, ok, "%q: player move %v does not apply", src, m.kind) {
				return
			}
			if !check(t, after, src) { return }
		}
	}
}

@(test)
given_an_equation_when_its_player_moves_are_listed_then_the_recommended_ones_come_first :: proc(
	t: ^testing.T,
) {
	for_starts_and_neighbours(
		t,
		proc(t: ^testing.T, eq: Equation, what: string) -> bool {
			recommended := valid_moves(eq)
			moves := player_moves(eq)
			next := 0 // recommended moves a tile lists, in order, lead the list
			for m in recommended.items[:recommended.count] {
				if !offered_anywhere(eq, m) { continue }
				if !testing.expectf(
					t,
					next < moves.count && moves.items[next] == m,
					"%q: player move %d should be the recommended %v",
					what,
					next,
					m.kind,
				) {
					return false
				}
				next += 1
			}
			return true
		},
	)
}

@(test)
given_an_equation_when_its_player_moves_are_listed_then_every_tile_move_is_there :: proc(
	t: ^testing.T,
) {
	for_starts_and_neighbours(t, proc(t: ^testing.T, eq: Equation, what: string) -> bool {
		tokens := tokenize(eq)
		for i in 0 ..< tokens.count {
			by_tile := tile_moves(eq, i)
			for m in by_tile.items[:by_tile.count] {
				if !testing.expectf(
					t,
					player_can(eq, m),
					"%q: tile %d offers %v, missing from player_moves",
					what,
					i,
					m.kind,
				) {
					return false
				}
			}
		}
		return true
	})
}

@(test)
given_an_equation_when_its_player_moves_are_listed_then_each_is_offered_somewhere_once_and_applies :: proc(
	t: ^testing.T,
) {
	for_starts_and_neighbours(t, proc(t: ^testing.T, eq: Equation, what: string) -> bool {
		moves := player_moves(eq)
		if !testing.expectf(
			t,
			moves.count < MAX_PLAYER_MOVES,
			"%q: the list is full, moves may have been dropped",
			what,
		) {
			return false
		}
		for m, i in moves.items[:moves.count] {
			if !testing.expectf(
				t,
				offered_anywhere(eq, m),
				"%q: %v is offered nowhere",
				what,
				m.kind,
			) {
				return false
			}
			for other in moves.items[:i] {
				if !testing.expectf(t, other != m, "%q: %v is listed twice", what, m.kind) {
					return false
				}
			}
			if _, ok := apply_move(eq, m);
			   !testing.expectf(t, ok, "%q: %v does not apply", what, m.kind) {
				return false
			}
		}
		return true
	})
}

@(test)
given_a_term_tile_when_its_moves_are_listed_then_they_are_the_recommended_moves_touching_its_term :: proc(
	t: ^testing.T,
) {
	for_starts_and_neighbours(t, proc(t: ^testing.T, eq: Equation, what: string) -> bool {
		tokens := tokenize(eq)
		for i in 0 ..< tokens.count {
			tok := tokens.items[i]
			want: Move_List
			switch {
			case tok.term != NO_EXPR: want = valid_moves(eq, Maybe(Expr_Id)(tok.term))
			case tok.kind == .Operator: want = valid_moves(eq, i)
			}
			got := tile_moves(eq, i)
			if !testing.expectf(
				t,
				got == want,
				"%q: tile %d (%v) lists %d moves, the screen %d",
				what,
				i,
				tok.kind,
				got.count,
				want.count,
			) {
				return false
			}
		}
		return true
	})
}

@(test)
given_a_bracket_when_its_moves_are_listed_then_they_are_its_terms_and_out_of_range_there_are_none :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, START) // 3 ( x − 4 ) + 8 = 2x + 17
	// Brackets belong to the group term "3(x − 4)": selecting one selects it.
	testing.expect(t, tile_moves(eq, 1) == tile_moves(eq, 0), "\"(\" lists the 3's moves")
	testing.expect(t, tile_moves(eq, 5) == tile_moves(eq, 0), "\")\" lists the 3's moves")
	testing.expect_value(t, tile_moves(eq, -1).count, 0)
	testing.expect_value(t, tile_moves(eq, MAX_TOKENS).count, 0)
	testing.expect_value(t, tile_moves({}, 0).count, 0)
	testing.expect(t, tile_moves(eq, 0).count > 0, "the 3 tile offers Distribute")
}

@(test)
given_a_term_the_recommender_wants_combined_when_moves_are_listed_then_balancing_it_is_not_offered :: proc(
	t: ^testing.T,
) {
	// The screen's 8 tile lists only "Combine constants" here: no tile offers
	// "Subtract 8", so neither may the solver.
	eq := parse_ok(t, "3/2x − 6 + 8 = 2x + 17")
	moves := player_moves(eq)
	for m in moves.items[:moves.count] {
		balances_8 :=
			m.kind == .Subtract_From_Both &&
			!m.operand.has_var &&
			m.operand.coef == whole_rational(8)
		if !testing.expect(t, !balances_8, "Subtract 8 is not a move the screen offers") { return }
	}
	testing.expect(t, moves.count > 0, "there are moves")
}

@(test)
given_a_start_with_moves_when_its_player_moves_are_listed_then_there_are_some :: proc(
	t: ^testing.T,
) {
	// Positive control for the properties above, which pass on empty lists.
	moves := player_moves(parse_ok(t, START))
	testing.expectf(t, moves.count > valid_moves(parse_ok(t, START)).count, "got %d", moves.count)
}

@(test)
given_a_zero_value_equation_when_its_player_moves_are_listed_then_there_are_none :: proc(
	t: ^testing.T,
) {
	testing.expect_value(t, player_moves({}).count, 0)
}

// ============================================================================
// Feature: finding a shortest solution
//   Rule: the solver returns player moves that take the start to its target,
//         and no shorter sequence of player moves exists.
// ============================================================================

@(test)
given_a_start_that_is_already_solved_when_solved_then_no_moves_are_needed :: proc(t: ^testing.T) {
	for src in ([?]string{"x = 4", "14"}) {
		_, _, s := solve_text(t, src, 8)
		testing.expectf(t, s.status == .Solved, "%q: got %v", src, s.status)
		testing.expectf(t, s.count == 0, "%q: got %d moves", src, s.count)
	}
}

@(test)
given_one_move_puzzles_when_solved_then_the_solution_is_that_move :: proc(t: ^testing.T) {
	Case :: struct {
		start: string,
		kind:  Move_Kind,
	}
	cases := [?]Case {
		{"x + 7 = 12", .Subtract_From_Both},
		{"x − 3 = 4", .Add_To_Both},
		{"2x = 8", .Divide_Both},
		{"−x = 5", .Multiply_Both},
		{"2 + 3", .Combine_Constants},
	}
	for c in cases {
		_, _, s := solve_text(t, c.start, 8)
		if !testing.expectf(
			t,
			s.status == .Solved && s.count == 1,
			"%q: got %v with %d moves",
			c.start,
			s.status,
			s.count,
		) {
			return
		}
		testing.expectf(
			t,
			s.moves[0].kind == c.kind,
			"%q: got %v, want %v",
			c.start,
			s.moves[0].kind,
			c.kind,
		)
	}
}

@(test)
given_puzzles_of_known_length_when_solved_then_the_solution_is_shortest_and_reaches_the_target :: proc(
	t: ^testing.T,
) {
	for c in KNOWN_LENGTHS {
		start, target, s := solve_text(t, c.start, 8)
		if !testing.expectf(t, s.status == .Solved, "%q: got %v", c.start, s.status) { return }
		if !testing.expectf(
			t,
			s.count == c.shortest,
			"%q: %d moves, want %d",
			c.start,
			s.count,
			c.shortest,
		) {
			return
		}
		if !expect_replays_to_target(t, c.start, start, target, s) { return }
		// The oracle agrees: nothing shorter, and this length works.
		if !testing.expectf(
			t,
			!reachable_within(start, target, c.shortest - 1),
			"%q: the oracle finds a solution shorter than %d",
			c.start,
			c.shortest,
		) {
			return
		}
		if !testing.expectf(
			t,
			reachable_within(start, target, c.shortest),
			"%q: the oracle finds no solution of %d",
			c.start,
			c.shortest,
		) {
			return
		}
	}
}

@(test)
given_the_shipped_starts_when_solved_then_each_has_a_shortest_solution :: proc(t: ^testing.T) {
	for src in SHIPPED_STARTS {
		start, target, s := solve_text(t, src, MAX_SOLUTION_MOVES)
		if !testing.expectf(
			t,
			s.status == .Solved,
			"%q: got %v after %d states",
			src,
			s.status,
			s.states,
		) {
			return
		}
		if !expect_replays_to_target(t, src, start, target, s) { return }
		// Shortest: one move fewer is not enough. The oracle is exponential,
		// so beyond 3 moves the solver checks itself.
		if s.count <= 3 {
			if !testing.expectf(
				t,
				s.count == 0 || !reachable_within(start, target, s.count - 1),
				"%q: the oracle finds a solution shorter than %d",
				src,
				s.count,
			) {
				return
			}
		} else {
			shorter := solve(start, target, s.count - 1)
			if !testing.expectf(
				t,
				shorter.status == .No_Solution,
				"%q: %d moves, but %d allow %v",
				src,
				s.count,
				s.count - 1,
				shorter.status,
			) {
				return
			}
		}
	}
}

@(test)
given_a_solution_when_its_first_move_is_made_then_one_move_fewer_solves_the_rest :: proc(
	t: ^testing.T,
) {
	// What a hint relies on: the first move of a shortest solution leads on.
	for src in SHIPPED_STARTS {
		start, target, s := solve_text(t, src, MAX_SOLUTION_MOVES)
		if !testing.expectf(t, s.status == .Solved, "%q: got %v", src, s.status) { return }
		if s.count == 0 { continue }
		after, ok := apply_move(start, s.moves[0])
		if !testing.expectf(t, ok, "%q: the first move does not apply", src) { return }
		rest := solve(after, target, MAX_SOLUTION_MOVES)
		if !testing.expectf(
			t,
			rest.status == .Solved && rest.count == s.count - 1,
			"%q: after the first move, got %v with %d moves, want %d",
			src,
			rest.status,
			rest.count,
			s.count - 1,
		) {
			return
		}
	}
}

@(test)
given_too_few_moves_allowed_when_solved_then_there_is_no_solution :: proc(t: ^testing.T) {
	_, _, s := solve_text(t, START, 3)
	testing.expect_value(t, s.status, Solver_Status.No_Solution)
	testing.expect_value(t, s.count, 0)
	testing.expect(t, s.states > 1, "the search should visit states")
	_, _, s = solve_text(t, START, 4)
	testing.expect_value(t, s.status, Solver_Status.Solved)
}

@(test)
given_a_target_the_start_cannot_reach_when_solved_then_there_is_no_solution :: proc(
	t: ^testing.T,
) {
	Case :: struct {
		start, target: string,
	}
	cases := [?]Case {
		{"x + 7 = 12", "x = 6"}, // a wrong answer
		{"2x + 1 = 2x + 3", "x = 1"}, // no answer at all
	}
	for c in cases {
		s := solve(parse_ok(t, c.start), parse_ok(t, c.target), 8)
		testing.expectf(
			t,
			s.status == .No_Solution,
			"%q → %q: got %v",
			c.start,
			c.target,
			s.status,
		)
	}
}

@(test)
given_a_zero_value_start_or_target_when_solved_then_it_is_empty :: proc(t: ^testing.T) {
	start := parse_ok(t, "x + 7 = 12")
	target := parse_ok(t, "x = 5")
	testing.expect_value(t, solve({}, target, 8).status, Solver_Status.Empty)
	testing.expect_value(t, solve(start, {}, 8).status, Solver_Status.Empty)
	zero: Solver_Result
	testing.expect(t, zero.status != .Solved, "a zero value never reads as solved")
}

@(test)
given_the_same_puzzle_when_solved_twice_then_the_same_moves_come_back :: proc(t: ^testing.T) {
	_, _, a := solve_text(t, "3/2(x − 4) + 8 = 2x + 17", MAX_SOLUTION_MOVES)
	_, _, b := solve_text(t, "3/2(x − 4) + 8 = 2x + 17", MAX_SOLUTION_MOVES)
	if !testing.expect_value(t, a.status, Solver_Status.Solved) { return }
	testing.expect_value(t, b.count, a.count)
	testing.expect(t, a.moves == b.moves, "the same moves, in the same order")
}

@(test)
given_a_move_limit_outside_the_range_when_solved_then_it_is_clamped :: proc(t: ^testing.T) {
	_, _, s := solve_text(t, START, 1000)
	testing.expect_value(t, s.status, Solver_Status.Solved)
	testing.expect_value(t, s.count, 4)
	_, _, s = solve_text(t, "x + 7 = 12", -1)
	testing.expect_value(t, s.status, Solver_Status.No_Solution)
	_, _, s = solve_text(t, "x = 4", -1)
	testing.expect_value(t, s.status, Solver_Status.Solved)
}

@(private = "file")
recommended_within :: proc(eq, target: Equation, depth: int) -> bool {
	if is_solved(eq, target) { return true }
	if depth == 0 { return false }
	moves := valid_moves(eq)
	for m in moves.items[:moves.count] {
		after, ok := apply_move(eq, m)
		if ok && recommended_within(after, target, depth - 1) { return true }
	}
	return false
}

@(test)
given_a_puzzle_where_an_unrecommended_move_is_shorter_when_solved_then_the_solver_uses_it :: proc(
	t: ^testing.T,
) {
	// Distribute, subtract 2x, subtract 1 (it cancels a 1 on each side), swap
	// sides: 4 moves. Following only the recommender (combine the constants
	// first, cancel the right-hand 3x) takes 5.
	src :: "2(x + 1) + 1 = 3x + 1"
	start, target, s := solve_text(t, src, 8)
	if !testing.expect_value(t, s.status, Solver_Status.Solved) { return }
	if !testing.expect_value(t, s.count, 4) { return }
	if !expect_replays_to_target(t, src, start, target, s) { return }
	testing.expect(t, !reachable_within(start, target, 3), "the oracle finds no 3-move solution")
	testing.expect(t, !recommended_within(start, target, 4), "the recommender alone needs more")
	testing.expect(t, recommended_within(start, target, 5), "the recommender alone needs 5")
	eq := start
	unrecommended := 0
	for m in s.moves[:s.count] {
		recommended := valid_moves(eq)
		listed := false
		for c in recommended.items[:recommended.count] {
			if c == m { listed = true }
		}
		if !listed { unrecommended += 1 }
		eq, _ = apply_move(eq, m)
	}
	testing.expect(t, unrecommended > 0, "some move of the solution is not a recommended one")
}
