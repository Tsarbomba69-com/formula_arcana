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
