package algebra

import "core:testing"

@(test)
given_the_reference_formula_when_tokenized_then_nine_tiles_with_the_design_kinds_appear :: proc(
	t: ^testing.T,
) {
	tokens := tokenize(parse_ok(t, REFERENCE))

	want_text := [?]string{"3", "x", "−", "4", "=", "2", "x", "+", "17"}
	want_kind := [?]Token_Kind {
		.Constant,
		.Variable,
		.Operator,
		.Constant,
		.Operator,
		.Constant,
		.Variable,
		.Operator,
		.Constant,
	}
	testing.expect_value(t, tokens.count, len(want_text))
	for i in 0 ..< min(tokens.count, len(want_text)) {
		tok := tokens.items[i]
		expect_label(t, tok.text, want_text[i])
		testing.expect_value(t, tok.kind, want_kind[i])
	}
}

@(test)
given_the_start_formula_when_tokenized_then_parentheses_are_tiles_too :: proc(t: ^testing.T) {
	tokens := tokenize(parse_ok(t, START))

	want := [?]string{"3", "(", "x", "−", "4", ")", "+", "8", "=", "2", "x", "+", "17"}
	testing.expect_value(t, tokens.count, len(want))
	for i in 0 ..< min(tokens.count, len(want)) {
		expect_label(t, tokens.items[i].text, want[i])
	}
	testing.expect_value(t, tokens.items[1].kind, Token_Kind.Paren)
}

@(test)
given_tiles_of_one_term_when_tokenized_then_they_share_a_term_and_operators_have_none :: proc(
	t: ^testing.T,
) {
	tokens := tokenize(parse_ok(t, REFERENCE)) // 3 x − 4 = 2 x + 17

	testing.expect_value(t, tokens.items[0].term, tokens.items[1].term) // 3 and x are "3x"
	testing.expect(t, tokens.items[0].term != tokens.items[3].term, "3x and 4 are different terms")
	testing.expect_value(t, tokens.items[2].term, NO_EXPR) // −
	testing.expect_value(t, tokens.items[4].term, NO_EXPR) // =
	testing.expect_value(t, tokens.items[0].side, Side.Left)
	testing.expect_value(t, tokens.items[5].side, Side.Right)
}

// ============================================================================
// Feature: which moves are valid (left panel)
// ============================================================================

// ============================================================================
// T4 (rational numbers): the lexer recognizes '/' for fraction literals
// ============================================================================

@(test)
given_a_fraction_literal_when_lexed_then_number_slash_number_keep_their_spans :: proc(
	t: ^testing.T,
) {
	tokens, err := lex_source("7/2")
	testing.expect_value(t, err, Parse_Error.None)
	want_kind := [?]Source_Token_Kind{.Number, .Slash, .Number, .End}
	want_span := [?]Source_Span{{0, 1}, {1, 2}, {2, 3}, {3, 3}}
	testing.expect_value(t, tokens.count, len(want_kind))
	for i in 0 ..< min(tokens.count, len(want_kind)) {
		testing.expect_value(t, tokens.items[i].kind, want_kind[i])
		testing.expect_value(t, tokens.items[i].span, want_span[i])
	}
}

@(test)
given_spaces_around_the_slash_when_lexed_then_the_kinds_are_unchanged :: proc(t: ^testing.T) {
	tokens, err := lex_source("7 / 2")
	testing.expect_value(t, err, Parse_Error.None)
	want_kind := [?]Source_Token_Kind{.Number, .Slash, .Number, .End}
	testing.expect_value(t, tokens.count, len(want_kind))
	for i in 0 ..< min(tokens.count, len(want_kind)) {
		testing.expect_value(t, tokens.items[i].kind, want_kind[i])
	}
}

// ============================================================================
// Feature: tokens are small
//   Rule: a token holds the longest text a tile can show (a fraction of two
//         19-digit magnitudes; Rational refuses min(i64)), and no more.
// ============================================================================

@(test)
given_the_longest_constants_when_tokenized_then_their_text_is_whole :: proc(t: ^testing.T) {
	big := max(i64)
	widest, ok := make_rational(big, big - 1)
	if !testing.expect(t, ok, "max(i64)/(max(i64) − 1) is a rational") { return }
	cases := [?]struct {
		value: Rational,
		text:  string,
	} {
		{widest, "9223372036854775807/9223372036854775806"},
		{whole_rational(big), "9223372036854775807"},
	}
	for c in cases {
		eq := parse_ok(t, "x = 5")
		for i in 0 ..< eq.count {
			if n, is_num := eq.nodes[i].(Num); is_num && n.value == whole_rational(5) {
				eq.nodes[i] = Num{c.value}
			}
		}
		tokens := tokenize(eq)
		if !testing.expect_value(t, tokens.count, 3) { return }
		testing.expect_value(t, label_str(&tokens.items[2].text), c.text)
	}
	testing.expect(t, len(cases[0].text) <= TOKEN_TEXT_CAP, "the widest text fits")
}

@(test)
given_a_token_when_measured_then_it_takes_at_most_56_bytes :: proc(t: ^testing.T) {
	testing.expectf(t, size_of(Token) <= 56, "a token takes %d bytes", size_of(Token))
	testing.expectf(
		t,
		size_of(Token_List) <= MAX_TOKENS * 56 + 8,
		"a token list takes %d bytes",
		size_of(Token_List),
	)
}
