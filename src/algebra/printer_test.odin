package algebra

import "core:testing"

@(test)
given_an_ascii_equation_when_parsed_then_it_formats_with_canonical_spacing_and_minus :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, "3(x-4)+8=2x+17")
	expect_equation(t, eq, START)
}

@(test)
given_unicode_minus_and_extra_spaces_when_parsed_then_it_formats_canonically :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, "  3x  −  4 =   2x +17 ")
	expect_equation(t, eq, REFERENCE)
}

@(test)
given_a_coefficient_of_one_when_formatted_then_it_is_omitted :: proc(t: ^testing.T) {
	eq := parse_ok(t, "1x - 4 = 17")
	expect_equation(t, eq, "x − 4 = 17")
}

// ============================================================================
// T6 (rational numbers): printing and tiles
// ============================================================================

@(test)
given_a_subtracted_fraction_when_printed_then_it_is_spaced_like_any_constant :: proc(
	t: ^testing.T,
) {
	expect_equation(t, parse_ok(t, "x-7/2=1/3"), "x − 7/2 = 1/3")
}

@(test)
given_a_subtracted_fraction_when_tokenized_then_it_is_one_constant_tile :: proc(t: ^testing.T) {
	tokens := tokenize(parse_ok(t, "x − 7/2 = 1/3"))
	want_text := [?]string{"x", "−", "7/2", "=", "1/3"}
	testing.expect_value(t, tokens.count, len(want_text))
	for i in 0 ..< min(tokens.count, len(want_text)) {
		expect_label(t, tokens.items[i].text, want_text[i])
	}
	testing.expect_value(t, tokens.items[2].kind, Token_Kind.Constant)
	testing.expect_value(t, tokens.items[4].kind, Token_Kind.Constant)
}

// ---- BDD Scenario: products print as they read ----------------------------
//   Rule: a product never glues two numbers or drops a sign. Factors are
//     written side by side ("3x", "2(x + 1)", "2 × 3x") unless the next one is
//     a number or negative, then " × " joins them ("2 × 3 × 4", "x × 3",
//     "2 × (−3)"). A negative factor after the first is bracketed.
//   Rule: the tiles read back as format_equation prints the formula, and the
//     printed text parses back to a formula that prints the same.

@(test)
given_a_product_of_any_shape_when_printed_then_it_reads_as_its_value :: proc(t: ^testing.T) {
	Case :: struct {
		src, want: string,
		tiles:     []string,
	}
	cases := [?]Case {
		{"2 × 3 × 4 = 24", "2 × 3 × 4 = 24", {"2", "×", "3", "×", "4", "=", "24"}},
		{"2(3 × 4) = 24", "2 × 3 × 4 = 24", nil},
		{"2 × (3 × 4) = 24", "2 × 3 × 4 = 24", nil},
		{"x × 3 = 6", "x × 3 = 6", {"x", "×", "3", "=", "6"}},
		{"2x × 3 = 6", "2x × 3 = 6", nil},
		{"(2x)(3) = 6", "2x × 3 = 6", nil},
		{"−x × 3 = 6", "−x × 3 = 6", {"−", "x", "×", "3", "=", "6"}},
		{"−2 × 3 × 4 = 6", "−2 × 3 × 4 = 6", nil},
		{"2 × (−3) = 6", "2 × (−3) = 6", {"2", "×", "(", "−", "3", ")", "=", "6"}},
		{"x(−3) = 6", "x × (−3) = 6", nil},
		{"2 × (−3x) = 6", "2 × (−3x) = 6", nil},
		{"1 = 2 × 3 × 4 − 5", "1 = 2 × 3 × 4 − 5", nil},
		{"2(3x × 4) = 6", "2 × 3x × 4 = 6", nil}, // a factor that starts with a number
		{"2 × (−x) = 6", "2 × (−x) = 6", nil}, // −x hides its −1 but is still negative
		{"2(1x) = 6", "2x = 6", nil}, // a hidden 1 is skipped when choosing " × "
		{"(−2x)(3) = 6", "(−2x) × 3 = 6", {"(", "−", "2", "x", ")", "×", "3", "=", "6"}},
		// Unchanged shapes.
		{"(−3)x = 6", "−3x = 6", nil},
		{"2 × 3x = 6", "2 × 3x = 6", {"2", "×", "3", "x", "=", "6"}},
		{"2 × 3(x + 1) = 6", "2 × 3(x + 1) = 6", nil},
		{"3(x + 1)(x + 2) = 6", "3(x + 1)(x + 2) = 6", nil},
		{"2 × 1/2 = 1", "2 × 1/2 = 1", nil},
		{"−3(x − 4) = 6", "−3(x − 4) = 6", nil},
	}
	for c in cases {
		eq := parse_ok(t, c.src)
		buf: [256]u8
		got := format_equation(eq, buf[:])
		if !testing.expectf(t, got == c.want, "%q prints %q, want %q", c.src, got, c.want) {
			return
		}

		tokens := tokenize(eq)
		if c.tiles != nil {
			same := tokens.count == len(c.tiles)
			for i in 0 ..< min(tokens.count, len(c.tiles)) {
				same = same && label_str(&tokens.items[i].text) == c.tiles[i]
			}
			if !testing.expectf(t, same, "%q: tiles differ from %v", c.src, c.tiles) { return }
		}
		tile_buf: [256]u8
		tiles := format_tokens(tokens, 0, tokens.count - 1, tile_buf[:])
		if !testing.expectf(t, tiles == got, "%q: tiles read %q, want %q", c.src, tiles, got) {
			return
		}

		again, err := parse_equation(got)
		if !testing.expectf(
			t,
			err == .None,
			"%q: printed %q does not parse",
			c.src,
			got,
		) { return }
		buf2: [256]u8
		reprint := format_equation(again, buf2[:])
		if !testing.expectf(t, reprint == got, "%q reprints %q, want %q", got, reprint, got) {
			return
		}
	}
}

@(test)
given_minus_one_times_a_negative_factor_when_printed_then_both_signs_show :: proc(t: ^testing.T) {
	// The parser folds this sign away; a rewrite can still build −1 × (−3x).
	eq: Equation
	eq.nodes[0] = Num{whole_rational(-1)}
	eq.nodes[1] = Num{whole_rational(-3)}
	eq.nodes[2] = Var{'x'}
	eq.nodes[3] = Bin{.Mul, 1, 2}
	eq.nodes[4] = Bin{.Mul, 0, 3}
	eq.nodes[5] = Num{whole_rational(6)}
	eq.count = 6
	eq.lhs = 4
	eq.rhs = 5
	expect_equation(t, eq, "−1 × (−3x) = 6")
	tokens := tokenize(eq)
	buf: [64]u8
	testing.expect_value(
		t,
		format_tokens(tokens, 0, tokens.count - 1, buf[:]),
		"−1 × (−3x) = 6",
	)
}
