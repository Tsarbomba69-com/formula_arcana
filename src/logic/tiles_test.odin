package logic

import "core:strings"
import "core:testing"

// Joins tile texts the way the printer spaces symbols: one space either side
// of a binary connective, none anywhere else.
@(private = "file")
joined :: proc(tiles: Tile_List) -> string {
	tiles := tiles
	b := strings.builder_make(context.temp_allocator)
	for tile in tiles.items[:tiles.count] {
		if tile.kind == .Connective {
			strings.write_string(&b, " ")
			strings.write_string(&b, tile.text)
			strings.write_string(&b, " ")
		} else {
			strings.write_string(&b, tile.text)
		}
	}
	return strings.to_string(b)
}

@(private = "file")
expect_tiles :: proc(
	t: ^testing.T,
	src: string,
	want: []struct {
		kind: Tile_Kind,
		text: string,
		path: string, // node_at path of the subformula the tile selects
	},
	loc := #caller_location,
) {
	f := parse_ok(t, src, loc)
	tiles := formula_tiles(f)
	if !testing.expectf(
		t,
		tiles.count == len(want),
		"%q: %d tiles, want %d",
		src,
		tiles.count,
		len(want),
		loc = loc,
	) {
		return
	}
	for w, i in want {
		tile := tiles.items[i]
		testing.expectf(
			t,
			tile.kind == w.kind && tile.text == w.text && tile.node == node_at(t, f, w.path, loc),
			"%q tile %d: got %v %q at node %d, want %v %q at %q",
			src,
			i,
			tile.kind,
			tile.text,
			tile.node,
			w.kind,
			w.text,
			w.path,
			loc = loc,
		)
	}
}

// ============================================================================
// Feature: a formula as tiles
//   Rule: the tiles read exactly like the printed formula, and each names the
//         subformula clicking it selects: a letter itself, ¬ its negation, a
//         connective the whole part it joins, a bracket what it encloses.
// ============================================================================

@(test)
given_a_simple_formula_when_split_into_tiles_then_each_tile_selects_its_part :: proc(
	t: ^testing.T,
) {
	expect_tiles(
		t,
		"p ∧ q",
		{{.Letter, "p", "l"}, {.Connective, "∧", ""}, {.Letter, "q", "r"}},
	)
	expect_tiles(t, "¬p", {{.Negation, "¬", ""}, {.Letter, "p", "o"}})
	expect_tiles(t, "⊤", {{.Constant, "⊤", ""}})
}

@(test)
given_a_bracketed_formula_when_split_into_tiles_then_both_brackets_select_what_they_enclose :: proc(
	t: ^testing.T,
) {
	expect_tiles(
		t,
		"¬(p ∧ q) ∨ r",
		{
			{.Negation, "¬", "l"},
			{.Open, "(", "lo"},
			{.Letter, "p", "lol"},
			{.Connective, "∧", "lo"},
			{.Letter, "q", "lor"},
			{.Close, ")", "lo"},
			{.Connective, "∨", ""},
			{.Letter, "r", "r"},
		},
	)
}

@(test)
given_brackets_the_printer_drops_when_split_into_tiles_then_no_bracket_tiles_appear :: proc(
	t: ^testing.T,
) {
	// (p ∧ q) ∧ r prints without brackets, so its tiles have none either.
	expect_tiles(
		t,
		"(p ∧ q) ∧ r",
		{
			{.Letter, "p", "ll"},
			{.Connective, "∧", "l"},
			{.Letter, "q", "lr"},
			{.Connective, "∧", ""},
			{.Letter, "r", "r"},
		},
	)
}

@(test)
given_an_empty_formula_when_split_into_tiles_then_there_are_none :: proc(t: ^testing.T) {
	testing.expect_value(t, formula_tiles(Formula{}).count, 0)
	// Control: a real formula has tiles.
	testing.expect(t, formula_tiles(parse_ok(t, "p")).count > 0)
}

@(test)
given_the_largest_formula_when_split_into_tiles_then_they_fit :: proc(t: ^testing.T) {
	// MAX_NODES - 1 negations of p: one tile per node.
	buf: [MAX_NODES * 3 + 1]u8
	n := 0
	for _ in 0 ..< MAX_NODES - 1 {
		n += copy(buf[n:], "¬")
	}
	buf[n] = 'p'
	f := parse_ok(t, string(buf[:n + 1]))
	testing.expect_value(t, formula_tiles(f).count, MAX_NODES)
}

// ============================================================================
// Feature: tiles for any formula
//   Rule: for ANY formula, the tiles read exactly as the printed text, and
//         every subformula is selected by at least one tile.
// ============================================================================

@(test)
given_random_formulas_when_split_into_tiles_then_they_read_as_printed_and_reach_every_part :: proc(
	t: ^testing.T,
) {
	r := Rng {
		state = 0x6A09E667F3BCC909,
	}
	buf: [512]u8
	for trial in 0 ..< 300 {
		f: Formula
		f.root = random_node(&r, &f, 4)
		text := format_formula(f, buf[:])
		tiles := formula_tiles(f)
		if !testing.expectf(
			t,
			joined(tiles) == text,
			"trial %d: tiles read %q, the formula prints %q",
			trial,
			joined(tiles),
			text,
		) {
			return
		}
		reached: [MAX_NODES]bool
		for tile in tiles.items[:tiles.count] {
			if has_node(&f, tile.node) { reached[tile.node] = true }
		}
		for node in 0 ..< f.count {
			if !testing.expectf(
				t,
				reached[node],
				"trial %d: no tile of %q selects node %d",
				trial,
				text,
				node,
			) {
				return
			}
		}
	}
}
