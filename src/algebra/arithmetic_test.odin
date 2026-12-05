package algebra

import "core:testing"

// ============================================================================
// Feature: arithmetic expressions (no "=") simplify to a single number
//   Rule: products are evaluated before sums are combined (order of operations).
// ============================================================================

@(private = "file")
expression_ok :: proc(t: ^testing.T, src: string, loc := #caller_location) -> Equation {
	eq, err := parse_expression(src)
	testing.expectf(t, err == .None, "parsing %q failed with %v", src, err, loc = loc)
	return eq
}

@(test)
given_an_expression_when_parsed_then_it_has_no_right_side :: proc(t: ^testing.T) {
	eq := expression_ok(t, "2 + 3 × 4")
	testing.expect(t, is_expression(eq), "rhs is NO_EXPR")
	expect_equation(t, eq, "2 + 3 × 4")

	_, err := parse_expression("2 + 3 = 5")
	testing.expect_value(t, err, Parse_Error.Unexpected_Character)
}

@(test)
given_an_expression_when_tokenized_then_there_is_no_equals_tile :: proc(t: ^testing.T) {
	tokens := tokenize(expression_ok(t, "2 + 3 × 4"))
	testing.expect_value(t, tokens.count, 5)
	for i in 0 ..< tokens.count {
		testing.expect(t, label_str(&tokens.items[i].text) != "=", "no = tile")
	}
}

@(test)
given_a_sum_with_a_product_when_moves_are_listed_then_only_the_product_is_evaluated :: proc(
	t: ^testing.T,
) {
	eq := expression_ok(t, "2 + 3 × 4")
	moves := valid_moves(eq)
	testing.expect_value(t, moves.count, 1)
	if moves.count != 1 { return }
	testing.expect_value(t, moves.items[0].kind, Move_Kind.Multiply_Constants)
	expect_label(t, title_of(eq, moves.items[0]), "Multiply 3 × 4")
	expect_label(t, explain_move(eq, moves.items[0]), "3 × 4 becomes 12.")

	out, ok := apply_move(eq, moves.items[0])
	testing.expect(t, ok, "Multiply applies")
	expect_equation(t, out, "2 + 12")
	testing.expect(t, is_expression(out), "still an expression")
}

@(test)
given_two_products_when_one_is_evaluated_then_the_other_stays_written_out :: proc(t: ^testing.T) {
	eq := expression_ok(t, "3 × 4 − 2 × 5")
	moves := valid_moves(eq)
	testing.expect_value(t, moves.count, 2)
	if moves.count < 1 { return }
	out, ok := apply_move(eq, moves.items[0])
	testing.expect(t, ok, "Multiply applies")
	expect_equation(t, out, "12 − 2 × 5")
}

@(test)
given_an_expression_when_a_term_is_selected_then_no_balance_move_is_offered :: proc(
	t: ^testing.T,
) {
	eq := expression_ok(t, "2 + 12")
	tokens := tokenize(eq)
	for i in 0 ..< tokens.count {
		moves := valid_moves(eq, i)
		for m in moves.items[:moves.count] {
			testing.expectf(
				t,
				m.kind != .Add_To_Both && m.kind != .Subtract_From_Both,
				"token %d offers %v",
				i,
				m.kind,
			)
		}
	}
}

@(test)
given_the_times_operator_when_selected_then_it_offers_the_multiplication :: proc(t: ^testing.T) {
	eq := expression_ok(t, "2 + 3 × 4")
	tokens := tokenize(eq)
	times := -1
	for i in 0 ..< tokens.count {
		if label_str(&tokens.items[i].text) == "×" { times = i }
	}
	testing.expect(t, times >= 0, "a × tile")
	moves := valid_moves(eq, times)
	testing.expect_value(t, moves.count, 1)
	if moves.count ==
	   1 { testing.expect_value(t, moves.items[0].kind, Move_Kind.Multiply_Constants) }
}

@(test)
given_arithmetic_starts_when_the_first_move_is_always_taken_then_the_inferred_value_is_reached :: proc(
	t: ^testing.T,
) {
	Case :: struct {
		start, want: string,
	}
	cases := [?]Case {
		{"2 + 3 × 4", "14"},
		{"3 × 4 − 2 × 5", "2"},
		{"3(4 − 1) + 2", "11"},
		{"1/2 + 3/4", "5/4"},
		{"6 − 2 × 1/2", "5"},
		{"7", "7"},
	}
	for c in cases {
		eq := expression_ok(t, c.start)
		target, ok := infer_target(eq)
		testing.expectf(t, ok, "%q: target", c.start)
		if !ok { continue }
		buf: [LABEL_CAP * 2]u8
		testing.expectf(
			t,
			format_equation(target, buf[:]) == c.want,
			"%q: target %q",
			c.start,
			format_equation(target, buf[:]),
		)
		for _ in 0 ..< 16 {
			if is_solved(eq, target) { break }
			moves := valid_moves(eq)
			if moves.count == 0 { break }
			eq, _ = apply_move(eq, moves.items[0])
		}
		testing.expectf(
			t,
			is_solved(eq, target),
			"%q: stuck at %q",
			c.start,
			format_equation(eq, buf[:]),
		)
	}
}

@(test)
given_an_expression_with_a_variable_when_the_target_is_inferred_then_none_is_found :: proc(
	t: ^testing.T,
) {
	_, ok := infer_target(expression_ok(t, "2x + 1"))
	testing.expect(t, !ok, "expressions are pure arithmetic")
}

@(test)
given_an_equation_target_when_an_expression_is_checked_then_it_is_not_solved :: proc(
	t: ^testing.T,
) {
	target, _ := infer_target(expression_ok(t, "2 + 3"))
	testing.expect(
		t,
		!is_solved(parse_ok(t, "x = 5"), target),
		"an equation never solves an expression",
	)
	testing.expect(t, is_solved(expression_ok(t, "5"), target), "5 solves 2 + 3")
}
