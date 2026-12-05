package logic

import "core:testing"

// ============================================================================
// Feature: printing never changes a formula
//   Rule: for ANY formula, the printed text parses back to the same tree and
//         reprints identically. Checked on random trees that mix every
//         connective at every nesting position, where bracket bugs hide.
//         The test stops at its first failure, so a bug reports once.
// ============================================================================

@(private = "file")
TRIALS :: 500

// A small deterministic xorshift generator, so a failure always reproduces.
@(private = "package")
Rng :: struct {
	state: u64,
}

@(private = "package")
next :: proc(r: ^Rng, n: int) -> int {
	r.state ~= r.state << 13
	r.state ~= r.state >> 7
	r.state ~= r.state << 17
	return int(r.state % u64(n))
}

@(private = "package")
push :: proc(f: ^Formula, n: Formula_Node) -> Formula_Id {
	id := Formula_Id(f.count)
	f.nodes[id] = n
	f.count += 1
	return id
}

// A random tree at most `depth` deep over p, q, r, s, ⊤ and ⊥. Up to depth 4
// it holds at most 31 nodes, inside MAX_NODES.
@(private = "package")
random_node :: proc(r: ^Rng, f: ^Formula, depth: int) -> Formula_Id {
	pick := depth == 0 ? next(r, 2) : next(r, 7)
	switch pick {
	case 0: return push(f, Var{name = u8('p' + next(r, 4))})
	case 1:
		if next(r, 4) == 0 { return push(f, Const{value = next(r, 2) == 0}) }
		return push(f, Var{name = u8('p' + next(r, 4))})
	case 2: return push(f, Not{operand = random_node(r, f, depth - 1)})
	}
	left := random_node(r, f, depth - 1)
	right := random_node(r, f, depth - 1)
	return push(f, Bin{op = Connective(pick - 3), left = left, right = right})
}

@(test)
given_random_formulas_when_printed_and_parsed_back_then_the_tree_and_text_are_unchanged :: proc(
	t: ^testing.T,
) {
	r := Rng {
		state = 0x9E3779B97F4A7C15,
	}
	for trial in 0 ..< TRIALS {
		// Given: a random formula.
		f: Formula
		f.root = random_node(&r, &f, 4)
		// When: it is printed, parsed back, and printed again.
		buf, again: [512]u8
		text := format_formula(f, buf[:])
		back, err := parse_formula(text)
		// Then: the same tree comes back, and it reprints identically.
		if !testing.expectf(t, err == .None, "trial %d: %q fails to parse: %v", trial, text, err) {
			return
		}
		if !testing.expectf(
			t,
			same_formula(back, f),
			"trial %d: %q parses to another tree",
			trial,
			text,
		) {
			return
		}
		if !testing.expect_value(t, format_formula(back, again[:]), text) { return }
		// And: it still means the same thing (a check independent of the tree
		// comparison).
		if !testing.expectf(
			t,
			check_equivalence(back, f).equivalent,
			"trial %d: %q",
			trial,
			text,
		) {
			return
		}
	}
}
