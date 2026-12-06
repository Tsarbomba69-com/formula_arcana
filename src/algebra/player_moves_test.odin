package algebra

import "core:testing"

// ============================================================================
// Feature: listing a state's player moves is cheap
//   Rule: player_moves gives exactly what the screen's tiles list, recommended
//         first, in order: the same list as composing tile_moves and
//         apply_move tile by tile. It works a state's moves out once, and the
//         solver once per equation it expands.
// ============================================================================

// The reference: player_moves as the screen defines it, composed from the
// public procedures tile by tile (each re-deriving the state's moves).
@(private = "file")
reference_player_moves :: proc(eq: Equation) -> (out: Player_Move_List) {
	if eq.count == 0 || eq.overflow { return }
	add :: proc(out: ^Player_Move_List, eq: Equation, m: Move) {
		for c in out.items[:out.count] {
			if c == m { return }
		}
		if out.count >= MAX_PLAYER_MOVES { return }
		if _, ok := apply_move(eq, m); !ok { return }
		out.items[out.count] = m
		out.count += 1
	}
	tokens := tokenize(eq)
	by_tile: [MAX_TOKENS]Move_List
	for i in 0 ..< tokens.count { by_tile[i] = tile_moves(eq, i) }
	listed :: proc(by_tile: []Move_List, m: Move) -> bool {
		for list in by_tile {
			list := list
			for c in list.items[:list.count] {
				if c == m { return true }
			}
		}
		return false
	}
	recommended := valid_moves(eq)
	for m in recommended.items[:recommended.count] {
		if listed(by_tile[:tokens.count], m) { add(&out, eq, m) }
	}
	for &list in by_tile[:tokens.count] {
		for m in list.items[:list.count] { add(&out, eq, m) }
	}
	return
}

@(private = "file")
PLAYER_MOVE_STARTS := [?]string {
	"3/2(x − 4) + 8 = 2x + 17",
	"5(x − 1) + 3 = 2x + 16",
	"4x − 3 = 2x + 9",
	"3(2 − x) + 2x = 11",
	"2(x + 3) − 4 = 3(x − 1) + 2",
	"17 = x + 3",
	"−x = 5",
	"3 × 4 − 2 × 5",
	"3(4 − 1) + 2",
	"1/2 + 3/4",
}

// Checks `eq` against the reference, then the states `depth` more moves away.
@(private = "file")
expect_same_as_reference :: proc(t: ^testing.T, eq: Equation, what: string, depth: int) -> bool {
	got := player_moves(eq)
	want := reference_player_moves(eq)
	if !testing.expectf(
		t,
		got == want,
		"%q: player_moves lists %d moves, the tiles %d (or in another order)",
		what,
		got.count,
		want.count,
	) {
		return false
	}
	if depth == 0 { return true }
	for m in want.items[:want.count] {
		after, _ := apply_move(eq, m)
		if !expect_same_as_reference(t, after, what, depth - 1) { return false }
	}
	return true
}

@(test)
given_an_equation_when_its_player_moves_are_listed_then_they_are_the_tiles_moves_in_order :: proc(
	t: ^testing.T,
) {
	for src in PLAYER_MOVE_STARTS {
		if !expect_same_as_reference(t, parse_start_ok(t, src), src, 2) { return }
	}
	for seed in u64(1) ..= PROPERTY_TRIALS {
		rng := rng_init(seed)
		eq := gen_random_equation(&rng, 'x')
		if !expect_same_as_reference(t, eq, "a random equation", 1) { return }
	}
	testing.expect_value(t, player_moves({}).count, 0)
}

@(test)
given_an_equation_when_its_player_moves_are_listed_then_its_moves_are_worked_out_once :: proc(
	t: ^testing.T,
) {
	for src in PLAYER_MOVE_STARTS {
		eq := parse_start_ok(t, src)
		g_all_moves_calls = 0
		moves := player_moves(eq)
		if !testing.expectf(
			t,
			moves.count > 0 && g_all_moves_calls == 1,
			"%q: %d moves listed with %d analyses",
			src,
			moves.count,
			g_all_moves_calls,
		) {
			return
		}
	}
}

@(test)
given_an_equation_when_its_player_moves_are_listed_then_each_listed_move_is_performed_once :: proc(
	t: ^testing.T,
) {
	for src in PLAYER_MOVE_STARTS {
		eq := parse_start_ok(t, src)
		analysed := eq
		g_perform_calls = 0
		_ = alg_all_moves(&analysed)
		analysis := g_perform_calls // the analysis checks each move it offers
		g_perform_calls = 0
		moves := player_moves(eq)
		if !testing.expectf(
			t,
			g_perform_calls <= analysis + moves.count,
			"%q: %d performs to list %d moves (the analysis alone takes %d)",
			src,
			g_perform_calls,
			moves.count,
			analysis,
		) {
			return
		}
	}
}

@(test)
given_a_search_when_it_runs_then_it_works_out_each_equation_s_moves_once :: proc(t: ^testing.T) {
	start := parse_ok(t, "2(x + 3) − 4 = 3(x − 1) + 2")
	unreachable := parse_ok(t, "x = 999")
	g_all_moves_calls = 0
	r := solve(start, unreachable, 4)
	testing.expect_value(t, r.status, Solver_Status.No_Solution)
	// Each equation visited is expanded at most once (the last layer never).
	testing.expectf(
		t,
		g_all_moves_calls <= r.states,
		"%d analyses for %d equations visited",
		g_all_moves_calls,
		r.states,
	)
}

// ============================================================================
// Feature: performing a move leaves its equation alone
//   Rule: one equation can have several moves performed on it in turn (the
//         player-move listing does), each giving apply_move's result.
// ============================================================================

@(test)
given_an_equation_when_each_player_move_is_performed_on_it_in_turn_then_each_gives_apply_move_s_result :: proc(
	t: ^testing.T,
) {
	for src in PLAYER_MOVE_STARTS {
		eq := parse_start_ok(t, src)
		results: [MAX_PLAYER_MOVES]Equation
		moves := alg_player_moves(eq, results[:])
		shared := eq
		for m, i in moves.items[:moves.count] {
			want, _ := apply_move(eq, m)
			if !testing.expectf(
				t,
				results[i] == want,
				"%q: the listed result of %v is not apply_move's",
				src,
				m.kind,
			) {
				return
			}
			after, ok := alg_perform(&shared, m)
			if !testing.expectf(
				t,
				ok && after == want && shared == eq,
				"%q: performing %v changed the equation it was performed on",
				src,
				m.kind,
			) {
				return
			}
		}
	}
}

// ============================================================================
// Feature: a tile never lists a move that would overflow
//   Rule: the balance moves an operator tile anchors are checked before a
//         tile lists them (player_moves checks them itself, once each).
// ============================================================================

@(test)
given_a_balance_that_would_overflow_when_its_operator_tile_is_listed_then_it_is_left_out :: proc(
	t: ^testing.T,
) {
	// "x − 1 + 2 = max(i64)": the "−" tile anchors adding 1, which overflows.
	eq := parse_ok(t, "x − 1 + 2 = 5")
	for i in 0 ..< eq.count {
		if n, ok := eq.nodes[i].(Num); ok && n.value == whole_rational(5) {
			eq.nodes[i] = Num{whole_rational(max(i64))}
		}
	}
	tokens := tokenize(eq)
	if !testing.expect_value(t, label_str(&tokens.items[1].text), MINUS) { return }
	listed := tile_moves(eq, 1)
	testing.expect(t, listed.count > 0, "the tile still lists the moves that apply")
	for m in listed.items[:listed.count] {
		_, ok := apply_move(eq, m)
		testing.expectf(
			t,
			ok,
			"the \"−\" tile lists %v %v, which does not apply",
			m.kind,
			m.operand,
		)
	}
	testing.expect(
		t,
		player_moves(eq) == reference_player_moves(eq),
		"player_moves leaves it out too",
	)
}
