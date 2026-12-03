package algebra

import "core:testing"

// ============================================================================
// Feature: swap sides (a = b → b = a, the symmetric property)
//   Rule: offered only when the unknown sits on the right alone, so a start
//         like "12 = 3x" never dead-ends before "x on the left".
// ============================================================================

@(private = "file")
has_swap :: proc(list: Move_List) -> bool {
	moves := list
	for m in moves.items[:moves.count] {
		if m.kind == .Swap_Sides { return true }
	}
	return false
}

@(test)
given_the_unknown_only_on_the_right_when_moves_are_listed_then_swap_sides_is_offered :: proc(
	t: ^testing.T,
) {
	for src in ([]string{"12 = 3x", "−5 = x", "−15 = 1/2x", "2 = 1/2x + 17"}) {
		testing.expectf(t, has_swap(valid_moves(parse_ok(t, src))), "%q offers Swap sides", src)
	}
	for src in ([]string{"x = 3", "3x = 12", "2x + 1 = x + 4"}) {
		testing.expectf(t, !has_swap(valid_moves(parse_ok(t, src))), "%q has no Swap sides", src)
	}
}

@(test)
given_x_alone_on_the_right_when_sides_are_swapped_then_the_puzzle_is_solved :: proc(
	t: ^testing.T,
) {
	start := parse_ok(t, "−5 = x")
	target, ok := infer_target(start)
	testing.expect(t, ok, "target")
	moves := valid_moves(start)
	for m in moves.items[:moves.count] {
		if m.kind != .Swap_Sides { continue }
		expect_label(t, title_of(start, m), "Swap sides")
		out, applied := apply_move(start, m)
		testing.expect(t, applied, "Swap applies")
		expect_equation(t, out, "x = −5")
		testing.expect(t, is_solved(out, target), "x = −5 is solved")
		return
	}
	testing.fail_now(t, "no Swap sides move")
}

@(test)
given_the_equals_tile_when_selected_then_it_lists_only_swap_sides :: proc(t: ^testing.T) {
	eq := parse_ok(t, "12 = 3x")
	tokens := tokenize(eq)
	equals := -1
	for i in 0 ..< tokens.count {
		if label_str(&tokens.items[i].text) == "=" { equals = i }
	}
	testing.expect(t, equals >= 0, "an = tile")
	moves := valid_moves(eq, equals)
	testing.expect_value(t, moves.count, 1)
	if moves.count == 1 { testing.expect_value(t, moves.items[0].kind, Move_Kind.Swap_Sides) }
}

@(test)
given_a_side_that_is_zero_when_a_term_is_moved_onto_it_then_the_zero_is_replaced :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, "0 = 15 + 1/2x")
	tokens := tokenize(eq)
	for i in 0 ..< tokens.count {
		if label_str(&tokens.items[i].text) != "x" { continue }
		moves := valid_moves(eq, i)
		for m in moves.items[:moves.count] {
			if m.kind != .Subtract_From_Both { continue }
			out, ok := apply_move(eq, m)
			testing.expect(t, ok, "Subtract applies")
			expect_equation(t, out, "−1/2x = 15")
			return
		}
	}
	testing.fail_now(t, "no Subtract 1/2x move on the x tile")
}
