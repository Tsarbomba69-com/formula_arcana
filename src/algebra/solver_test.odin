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
