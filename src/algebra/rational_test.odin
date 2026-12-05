package algebra

import "core:testing"

// Rational numbers: focused unit tests (T1–T3) and algebra-level BDD scenarios.

// Builds a canonical Rational for test inputs. Expected values are written as
// literals (Rational{7, 2}) so a broken make_rational cannot satisfy them.
@(private = "package")
rat :: proc(num: i64, den: i64 = 1) -> Rational {
	r, _ := make_rational(num, den)
	return r
}

// ============================================================================
// T1: make_rational — canonical form
// ============================================================================

@(test)
make_rational_reduces_and_normalizes_the_sign :: proc(t: ^testing.T) {
	Case :: struct {
		num, den: i64,
		want:     Rational,
	}
	cases := [?]Case {
		{6, 4, {3, 2}},
		{3, -6, {-1, 2}},
		{-3, -6, {1, 2}},
		{0, 5, {0, 1}},
		{0, -5, {0, 1}},
		{7, 1, {7, 1}},
		{-14, 7, {-2, 1}},
	}
	for c in cases {
		got, ok := make_rational(c.num, c.den)
		testing.expectf(t, ok, "%d/%d should be representable", c.num, c.den)
		testing.expectf(t, got == c.want, "%d/%d: got %v, want %v", c.num, c.den, got, c.want)
	}
}

@(test)
make_rational_refuses_a_zero_denominator_and_overflow :: proc(t: ^testing.T) {
	_, ok := make_rational(5, 0)
	testing.expect(t, !ok, "n/0 is not a number")
	_, ok = make_rational(min(i64), -1)
	testing.expect(t, !ok, "min(i64)/−1 overflows when the sign moves to the numerator")
}

// ============================================================================
// T2: checked arithmetic
// ============================================================================

@(test)
rational_arithmetic_is_exact :: proc(t: ^testing.T) {
	Op :: enum {
		Add,
		Sub,
		Mul,
		Div,
	}
	Case :: struct {
		op:   Op,
		a, b: Rational,
		want: Rational,
	}
	cases := [?]Case {
		{.Add, {1, 2}, {1, 3}, {5, 6}},
		{.Sub, {1, 2}, {1, 2}, {0, 1}},
		{.Mul, {2, 3}, {3, 4}, {1, 2}},
		{.Div, {7, 1}, {2, 1}, {7, 2}},
		{.Div, {6, 1}, {-4, 1}, {-3, 2}},
		{.Add, {-7, 2}, {7, 2}, {0, 1}},
	}
	for c in cases {
		got: Rational
		ok: bool
		switch c.op {
		case .Add: got, ok = add_rational(c.a, c.b)
		case .Sub: got, ok = subtract_rational(c.a, c.b)
		case .Mul: got, ok = multiply_rational(c.a, c.b)
		case .Div: got, ok = divide_rational(c.a, c.b)
		}
		testing.expectf(t, ok, "%v %v %v should succeed", c.a, c.op, c.b)
		testing.expectf(t, got == c.want, "%v %v %v: got %v, want %v", c.a, c.op, c.b, got, c.want)
	}
}

@(test)
rational_arithmetic_refuses_division_by_zero_and_overflow :: proc(t: ^testing.T) {
	_, ok := divide_rational({1, 2}, {0, 1})
	testing.expect(t, !ok, "÷ 0 is refused")
	_, ok = add_rational({max(i64), 1}, {1, 1})
	testing.expect(t, !ok, "max(i64) + 1 overflows")
	_, ok = multiply_rational({max(i64), 1}, {2, 1})
	testing.expect(t, !ok, "max(i64) × 2 overflows")
	_, ok = add_rational({1, 999999937}, {1, 999999929})
	testing.expect(t, ok, "a sum whose denominator fits in i64 succeeds")
}

// ============================================================================
// T3: format_rational, is_integer
// ============================================================================

@(test)
format_rational_writes_canonical_text :: proc(t: ^testing.T) {
	Case :: struct {
		r:    Rational,
		want: string,
	}
	cases := [?]Case {
		{{7, 2}, "7/2"},
		{{-7, 2}, "−7/2"},
		{{4, 1}, "4"},
		{{0, 1}, "0"},
		{{-3, 1}, "−3"},
	}
	for c in cases {
		buf: [32]u8
		testing.expect_value(t, format_rational(c.r, buf[:]), c.want)
	}
}

@(test)
format_rational_truncates_into_a_small_buffer :: proc(t: ^testing.T) {
	buf: [3]u8
	text := format_rational({-123, 4}, buf[:])
	testing.expect(t, len(text) <= len(buf), "never writes past the buffer")
}

@(test)
is_integer_is_true_only_for_whole_numbers :: proc(t: ^testing.T) {
	testing.expect(t, is_integer({4, 1}), "4 is whole")
	testing.expect(t, is_integer({0, 1}), "0 is whole")
	testing.expect(t, !is_integer({7, 2}), "7/2 is not whole")
}

// ============================================================================
// Feature: writing fractions
//   Rule: a fraction is NUMBER '/' NUMBER, stored in lowest terms, printed
//         inline as one tile; whole values never show a denominator.
// ============================================================================

@(test)
given_a_fraction_literal_when_parsed_then_it_formats_unchanged :: proc(t: ^testing.T) {
	expect_equation(t, parse_ok(t, "x = 7/2"), "x = 7/2")
}

@(test)
given_an_unreduced_fraction_when_parsed_then_it_is_stored_in_lowest_terms :: proc(t: ^testing.T) {
	expect_equation(t, parse_ok(t, "x = 14/4"), "x = 7/2")
}

@(test)
given_a_whole_fraction_when_parsed_then_it_prints_as_an_integer :: proc(t: ^testing.T) {
	expect_equation(t, parse_ok(t, "x = 6/3"), "x = 2")
}

@(test)
given_a_negative_fraction_when_tokenized_then_sign_and_value_are_two_tiles :: proc(t: ^testing.T) {
	tokens := tokenize(parse_ok(t, "x = −7/2"))
	want_text := [?]string{"x", "=", "−", "7/2"}
	want_kind := [?]Token_Kind{.Variable, .Operator, .Operator, .Constant}
	testing.expect_value(t, tokens.count, len(want_text))
	for i in 0 ..< min(tokens.count, len(want_text)) {
		expect_label(t, tokens.items[i].text, want_text[i])
		testing.expect_value(t, tokens.items[i].kind, want_kind[i])
	}
}

@(test)
given_a_zero_denominator_when_parsed_then_division_by_zero_is_reported :: proc(t: ^testing.T) {
	_, err := parse_equation("x = 7/0")
	testing.expect_value(t, err, Parse_Error.Division_By_Zero)
}

@(test)
given_division_by_a_variable_expression_when_parsed_then_it_is_unsupported :: proc(t: ^testing.T) {
	_, err := parse_equation("x/2 = 3")
	testing.expect_value(t, err, Parse_Error.Unsupported_Division)
}

// ============================================================================
// Feature: moves with fractions
//   Rule: fractions behave like any other constant; on "ax = c" Divide by a is
//         always offered and lands on the exact value c/a.
// ============================================================================

@(private = "file")
only_move :: proc(t: ^testing.T, eq: Equation, loc := #caller_location) -> (m: Move, ok: bool) {
	moves := valid_moves(eq)
	testing.expectf(t, moves.count == 1, "want exactly one move, got %d", moves.count, loc = loc)
	if moves.count != 1 { return }
	return moves.items[0], true
}

@(private = "file")
apply_titled :: proc(
	t: ^testing.T,
	src: string,
	title: string,
	loc := #caller_location,
) -> (
	out: Equation,
	ok: bool,
) {
	eq := parse_ok(t, src, loc)
	moves := valid_moves(eq)
	for m in moves.items[:moves.count] {
		label := title_of(eq, m)
		if label_str(&label) != title { continue }
		out, ok = apply_move(eq, m)
		testing.expectf(t, ok, "%q should apply to %q", title, src, loc = loc)
		return
	}
	testing.expectf(t, false, "%q should be offered on %q", title, src, loc = loc)
	return
}

@(test)
given_an_inexact_coefficient_when_moves_are_listed_then_divide_is_offered :: proc(t: ^testing.T) {
	eq := parse_ok(t, "2x = 7")
	m, ok := only_move(t, eq)
	if !ok { return }
	testing.expect_value(t, m.kind, Move_Kind.Divide_Both)
	expect_label(t, title_of(eq, m), "Divide by 2")
}

@(test)
given_2x_equals_7_when_dividing_by_2_then_x_equals_7_halves :: proc(t: ^testing.T) {
	out, ok := apply_titled(t, "2x = 7", "Divide by 2")
	if !ok { return }
	expect_equation(t, out, "x = 7/2")
	testing.expect(t, is_solved(out, parse_ok(t, "x = 7/2")), "x = 7/2 meets the goal")
}

@(test)
given_a_negative_coefficient_when_dividing_then_the_fraction_carries_the_sign :: proc(
	t: ^testing.T,
) {
	out, ok := apply_titled(t, "−4x = 6", "Divide by −4")
	if !ok { return }
	expect_equation(t, out, "x = −3/2")
}

@(test)
given_a_fractional_constant_when_subtracted_from_both_sides_then_constants_merge_exactly :: proc(
	t: ^testing.T,
) {
	out, ok := apply_titled(t, "x + 1/2 = 3", "Subtract 1/2")
	if !ok { return }
	expect_equation(t, out, "x = 5/2")
}

@(test)
given_a_fraction_and_an_integer_when_combined_then_the_sum_is_exact :: proc(t: ^testing.T) {
	out, ok := apply_titled(t, "1/2 + 3 = x", "Combine constants")
	if !ok { return }
	expect_equation(t, out, "7/2 = x")
}

@(test)
given_a_group_with_a_fraction_when_distributed_then_each_term_is_scaled_exactly :: proc(
	t: ^testing.T,
) {
	out, ok := apply_titled(t, "3(x − 1/2) = 4", "Distributive property")
	if !ok { return }
	expect_equation(t, out, "3x − 3/2 = 4")
}

@(test)
given_a_fractional_coefficient_when_moves_are_listed_then_multiply_by_its_reciprocal_solves_it :: proc(
	t: ^testing.T,
) {
	out, ok := apply_titled(t, "1/2x = 3", "Multiply by 2")
	if !ok { return }
	expect_equation(t, out, "x = 6")
}

@(test)
given_a_fractional_multiplier_when_distributed_then_each_term_is_scaled_exactly :: proc(
	t: ^testing.T,
) {
	out, ok := apply_titled(t, "3/2(x − 4) + 8 = 2x + 17", "Distributive property")
	if !ok { return }
	expect_equation(t, out, "3/2x − 6 + 8 = 2x + 17")
}

@(test)
given_2x_equals_7_when_divide_is_described_then_labels_match_the_integer_wording :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, "2x = 7")
	m, ok := only_move(t, eq)
	if !ok { return }
	view := describe_move(eq, m)
	expect_label(t, view.title, "Divide by 2")
	expect_label(t, view.preview, "2x ÷ 2 = 7 ÷ 2")
	expect_label(t, explain_move(eq, m), "Divided both sides by 2.")
}
