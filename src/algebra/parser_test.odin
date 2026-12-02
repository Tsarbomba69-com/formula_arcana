package algebra

import "core:testing"

@(test)
given_no_equals_sign_when_parsed_then_missing_equals_is_reported :: proc(t: ^testing.T) {
	_, err := parse_equation("3x − 4")
	testing.expect_value(t, err, Parse_Error.Missing_Equals)
}

@(test)
given_unbalanced_parentheses_when_parsed_then_unbalanced_parens_is_reported :: proc(
	t: ^testing.T,
) {
	_, err := parse_equation("3(x − 4 = 17")
	testing.expect_value(t, err, Parse_Error.Unbalanced_Parens)
}

@(test)
given_an_unknown_character_when_parsed_then_unexpected_character_is_reported :: proc(
	t: ^testing.T,
) {
	_, err := parse_equation("3x # 4 = 17")
	testing.expect_value(t, err, Parse_Error.Unexpected_Character)
}

@(test)
given_empty_input_when_parsed_then_empty_is_reported :: proc(t: ^testing.T) {
	_, err := parse_equation("   ")
	testing.expect_value(t, err, Parse_Error.Empty)
}

// ============================================================================
// Feature: formula tiles (tokens)
// ============================================================================

// ============================================================================
// T5 (rational numbers): fraction literals and their errors
// ============================================================================

@(test)
given_a_fraction_literal_when_parsed_then_the_right_side_is_one_number_node :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, "x = 7/2")
	_, is_num := alg_node(&eq, eq.rhs).(Num)
	testing.expect(t, is_num, "7/2 is a single Num, not a division node")
	expect_equation(t, eq, "x = 7/2")
}

@(test)
given_unsupported_divisions_when_parsed_then_each_reports_its_error :: proc(t: ^testing.T) {
	Case :: struct {
		src:  string,
		want: Parse_Error,
	}
	cases := [?]Case {
		{"x = 7/0", .Division_By_Zero},
		{"x/2 = 3", .Unsupported_Division},
		{"(x + 1)/2 = 3", .Unsupported_Division},
		{"x = 7/2/3", .Unsupported_Division},
		{"x = 7/(2)", .Unsupported_Division},
	}
	for c in cases {
		_, err := parse_equation(c.src)
		testing.expectf(t, err == c.want, "%q: got %v, want %v", c.src, err, c.want)
	}
}
