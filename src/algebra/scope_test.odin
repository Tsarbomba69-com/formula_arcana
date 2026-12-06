package algebra

import "core:testing"

// ============================================================================
// Feature: the text of what a tile selects
//   Rule: a term's tiles (its sign included) and the operands of an operator,
//         printed with the canonical spacing, read as the formula prints them.
// ============================================================================

@(private = "file")
token_index :: proc(tokens: ^Token_List, text: string, nth := 0) -> int {
	seen := 0
	for i in 0 ..< tokens.count {
		if label_str(&tokens.items[i].text) != text { continue }
		if seen == nth { return i }
		seen += 1
	}
	return -1
}

@(private = "file")
span_text :: proc(tokens: ^Token_List, span: [2]int, buf: []u8) -> string {
	return format_tokens(tokens^, span[0], span[1], buf)
}

@(test)
given_any_equation_when_all_its_tiles_are_printed_then_it_reads_as_format_equation :: proc(
	t: ^testing.T,
) {
	starts := [?]string {
		START,
		"3/2(x − 4) + 8 = 2x + 17",
		"3(2 − x) + 2x = 11",
		"−x = 5",
		"x = −30",
		"2 + 3 × 4",
		"3 × 4 − 2 × 5",
		"6 − 2 × 1/2",
		"−3(x − 4) − 2 = −x",
	}
	for src in starts {
		eq: Equation
		err: Parse_Error
		eq, err = parse_equation(src)
		if err == .Missing_Equals { eq, err = parse_expression(src) }
		if !testing.expectf(t, err == .None, "%q parses", src) { return }
		// The start and every equation a move away.
		equations: [MAX_PLAYER_MOVES + 1]Equation
		equations[0] = eq
		n := 1
		moves := player_moves(eq)
		for m in moves.items[:moves.count] {
			if after, ok := apply_move(eq, m); ok {
				equations[n] = after
				n += 1
			}
		}
		for e in equations[:n] {
			tokens := tokenize(e)
			a, b: [LABEL_CAP * 2]u8
			got := format_tokens(tokens, 0, tokens.count - 1, a[:])
			want := format_equation(e, b[:])
			if !testing.expectf(
				t,
				got == want,
				"tiles read %q, the formula %q",
				got,
				want,
			) { return }
		}
	}
}

@(test)
given_a_term_when_its_span_is_printed_then_it_reads_with_its_sign :: proc(t: ^testing.T) {
	Case :: struct {
		src, tile: string,
		nth:       int,
		want:      string,
	}
	cases := [?]Case {
		{START, "3", 0, "3(x − 4)"}, // a group, brackets and all
		{START, "x", 0, "3(x − 4)"}, // any tile of the group selects it
		{START, "8", 0, "8"},
		{START, "17", 0, "17"},
		{"3x − 12 + 8 = 2x + 17", "12", 0, "−12"}, // the sign comes along
		{"−x = 5", "x", 0, "−x"}, // a leading sign too
		{"x = −30", "30", 0, "−30"},
		{"3 × 4 − 2 × 5", "5", 0, "−2 × 5"},
	}
	for c in cases {
		eq, err := parse_equation(c.src)
		if err == .Missing_Equals { eq, err = parse_expression(c.src) }
		if !testing.expectf(t, err == .None, "%q parses", c.src) { return }
		tokens := tokenize(eq)
		i := token_index(&tokens, c.tile, c.nth)
		if !testing.expectf(t, i >= 0, "%q has a %q tile", c.src, c.tile) { return }
		span, ok := term_span(tokens, tokens.items[i].term)
		if !testing.expectf(t, ok, "%q: %q is in a term", c.src, c.tile) { return }
		buf: [LABEL_CAP]u8
		got := span_text(&tokens, span, buf[:])
		testing.expectf(
			t,
			got == c.want,
			"%q, tile %q: got %q, want %q",
			c.src,
			c.tile,
			got,
			c.want,
		)
	}
}

@(test)
given_an_operator_when_its_span_is_printed_then_it_reads_as_the_operation :: proc(t: ^testing.T) {
	Case :: struct {
		src, op: string,
		nth:     int,
		want:    string,
	}
	cases := [?]Case {
		{"3x − 4 = 2x + 17", "−", 0, "3x − 4"},
		{"3x − 4 = 2x + 17", "+", 0, "2x + 17"},
		{"3x − 12 + 8 = 2x + 17", "+", 0, "−12 + 8"}, // the left operand keeps its sign
		{START, "+", 0, "3(x − 4) + 8"}, // a whole group is one operand
		{START, "−", 0, "x − 4"}, // inside brackets: the inner operation
		{"−x + 3 = 5", "+", 0, "−x + 3"},
		{"3 × 4 − 2 × 5", "×", 0, "3 × 4"},
		{"3 × 4 − 2 × 5", "×", 1, "2 × 5"},
		{"3 × 4 − 2 × 5", "−", 0, "3 × 4 − 2 × 5"},
		{"6 − 2 × 1/2", "×", 0, "2 × 1/2"},
		{"2 × 3 × 4 = 24", "×", 1, "3 × 4"}, // each × joins its own two factors
		{"2x + 3(x − 1) = 5", "+", 0, "2x + 3(x − 1)"}, // a group on the right is one operand
		{"x = 2(x − 1) + 4", "+", 0, "2(x − 1) + 4"},
	}
	for c in cases {
		eq, err := parse_equation(c.src)
		if err == .Missing_Equals { eq, err = parse_expression(c.src) }
		if !testing.expectf(t, err == .None, "%q parses", c.src) { return }
		tokens := tokenize(eq)
		i := token_index(&tokens, c.op, c.nth)
		if !testing.expectf(t, i >= 0, "%q has operator %q #%d", c.src, c.op, c.nth) { return }
		span, ok := operation_span(tokens, i)
		if !testing.expectf(t, ok, "%q: %q has operands", c.src, c.op) { return }
		buf: [LABEL_CAP]u8
		got := span_text(&tokens, span, buf[:])
		testing.expectf(
			t,
			got == c.want,
			"%q, %q #%d: got %q, want %q",
			c.src,
			c.op,
			c.nth,
			got,
			c.want,
		)
	}
}

@(test)
given_the_equals_sign_or_a_leading_sign_when_its_span_is_asked_then_there_is_none :: proc(
	t: ^testing.T,
) {
	eq, _ := parse_equation("−x = 5")
	tokens := tokenize(eq)
	_, ok := operation_span(tokens, token_index(&tokens, "="))
	testing.expect(t, !ok, "\"=\" spans the whole equation, not an operation")
	_, ok = operation_span(tokens, 0) // the leading "−" is a sign, not an operation
	testing.expect(t, !ok, "a sign has no left operand")
	_, ok = operation_span(tokens, -1)
	testing.expect(t, !ok, "out of range")
	_, ok = operation_span(tokens, tokens.count)
	testing.expect(t, !ok, "past the end")

	inner, _ := parse_equation("5(−x + 1) = 3 × 4 × 5 + 1")
	tokens = tokenize(inner)
	_, ok = operation_span(tokens, token_index(&tokens, "−")) // a sign after "("
	testing.expect(t, !ok, "a sign inside brackets has no left operand")
	_, ok = operation_span(tokens, token_index(&tokens, "4")) // operands on both sides
	testing.expect(t, !ok, "a constant is not an operator")
	_, ok = term_span(tokens, NO_EXPR)
	testing.expect(t, !ok, "no term")
}
