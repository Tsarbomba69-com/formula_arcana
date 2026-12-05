package logic

import "core:testing"

// Shared helpers for the logic engine's tests. Formulas are written as text and
// read back as text, so each test reads like the puzzle it describes.

@(private = "package")
parse_ok :: proc(t: ^testing.T, src: string, loc := #caller_location) -> Formula {
	f, err := parse_formula(src)
	testing.expectf(t, err == .None, "parsing %q failed with %v", src, err, loc = loc)
	return f
}

@(private = "package")
formatted :: proc(f: Formula, buf: []u8) -> string {
	return format_formula(f, buf)
}

// Parses `src` and checks it prints as `want` (canonical form).
@(private = "package")
expect_canonical :: proc(t: ^testing.T, src, want: string, loc := #caller_location) {
	buf: [LABEL_CAP * 2]u8
	testing.expect_value(t, formatted(parse_ok(t, src, loc), buf[:]), want, loc = loc)
}

@(private = "package")
expect_parse_error :: proc(
	t: ^testing.T,
	src: string,
	want: Parse_Error,
	loc := #caller_location,
) {
	f, err := parse_formula(src)
	testing.expectf(t, err == want, "parsing %q: got %v, want %v", src, err, want, loc = loc)
	testing.expectf(
		t,
		f.count == 0,
		"a failed parse of %q leaves an empty formula",
		src,
		loc = loc,
	)
}

// The formula's truth table as a string of 0s and 1s, one per row, over
// `order` (letters as written, e.g. "pq"): rows go false before true with the
// last letter changing fastest. So "p ∧ q" over "pq" reads "0001".
@(private = "package")
truth_table :: proc(f: Formula, order: string, buf: []u8) -> string {
	rows := 1 << uint(len(order))
	for row in 0 ..< rows {
		true_vars: Var_Set
		for letter, i in order {
			bit: int = len(order) - 1 - i // letters are ASCII, so byte index == position
			if row & (1 << uint(bit)) != 0 { true_vars += {letter} }
		}
		buf[row] = evaluate(f, true_vars) ? '1' : '0'
	}
	return string(buf[:rows])
}

@(private = "package")
expect_truth_table :: proc(t: ^testing.T, src, order, want: string, loc := #caller_location) {
	buf: [64]u8
	got := truth_table(parse_ok(t, src, loc), order, buf[:])
	testing.expectf(
		t,
		got == want,
		"%q over %s: got %s, want %s",
		src,
		order,
		got,
		want,
		loc = loc,
	)
}

// The subformula reached from the root by `path`: "l" / "r" step into a binary
// connective's left / right operand, "o" into a negation's operand, and ""
// is the root itself. So in "q ∧ ¬(p ∨ r)", "r" is ¬(p ∨ r) and "ro" is p ∨ r.
@(private = "package")
node_at :: proc(t: ^testing.T, f: Formula, path: string, loc := #caller_location) -> Formula_Id {
	id := f.root
	for step in path {
		ok := false
		switch n in f.nodes[id] {
		case Bin:
			if step == 'l' { id, ok = n.left, true }
			if step == 'r' { id, ok = n.right, true }
		case Not: if step == 'o' { id, ok = n.operand, true }
		case Var, Const:
		}
		if !ok {
			testing.expectf(t, false, "path %q leaves the formula at %q", path, step, loc = loc)
			return NO_FORMULA
		}
	}
	return id
}

// Applies `rule` in `direction` at `path` of `src`, and returns the result's
// text, or "" if the move was refused.
@(private = "package")
rewrite :: proc(
	t: ^testing.T,
	src, path: string,
	rule: Rule,
	direction: Direction,
	buf: []u8,
	loc := #caller_location,
) -> (
	text: string,
	err: Move_Error,
) {
	f := parse_ok(t, src, loc)
	result := apply_move(f, {rule = rule, direction = direction, at = node_at(t, f, path, loc)})
	if result.error != .None { return "", result.error }
	return format_formula(result.formula, buf), .None
}

@(private = "package")
expect_rewrite :: proc(
	t: ^testing.T,
	src, path: string,
	rule: Rule,
	direction: Direction,
	want: string,
	loc := #caller_location,
) {
	buf: [LABEL_CAP * 2]u8
	got, err := rewrite(t, src, path, rule, direction, buf[:], loc)
	testing.expectf(
		t,
		err == .None && got == want,
		"%v %v at %q of %q: got %q (%v), want %q",
		rule,
		direction,
		path,
		src,
		got,
		err,
		want,
		loc = loc,
	)
}

@(private = "package")
expect_refused :: proc(
	t: ^testing.T,
	src, path: string,
	rule: Rule,
	direction: Direction,
	loc := #caller_location,
) {
	f := parse_ok(t, src, loc)
	result := apply_move(f, {rule = rule, direction = direction, at = node_at(t, f, path, loc)})
	testing.expectf(
		t,
		result.error == .Not_Applicable,
		"%v %v at %q of %q should be refused, got %v",
		rule,
		direction,
		path,
		src,
		result.error,
		loc = loc,
	)
	testing.expectf(
		t,
		same_formula(result.formula, f),
		"a refused move leaves %q unchanged",
		src,
		loc = loc,
	)
}
