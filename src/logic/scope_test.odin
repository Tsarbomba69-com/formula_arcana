package logic

import "core:testing"

// ============================================================================
// Feature: the scope line names the selected subformula
//   Rule: a tile's subformula is the run of tiles under it, without its own
//         outer brackets, printed with the canonical spacing, read as the
//         formula prints it. Mirrors algebra/scope_test.odin.
// ============================================================================

@(private = "file")
tile_index :: proc(tiles: ^Tile_List, text: string, nth := 0) -> int {
	seen := 0
	for i in 0 ..< tiles.count {
		if tiles.items[i].text != text { continue }
		if seen == nth { return i }
		seen += 1
	}
	return -1
}

@(test)
given_any_formula_when_all_its_tiles_are_printed_then_it_reads_as_format_formula :: proc(
	t: ^testing.T,
) {
	sources := [?]string {
		"p",
		"¬p ∨ ¬q",
		"(p ∨ q) ∧ r",
		"p ∧ (q ∧ r)",
		"¬(p ∨ q) → r",
		"p ↔ ¬¬q",
		"(p → q) ∧ (⊤ ∨ ⊥)",
	}
	for src in sources {
		f, err := parse_formula(src)
		if !testing.expectf(t, err == .None, "%q parses", src) { return }
		tiles := formula_tiles(f)
		want_buf, got_buf: [SCOPE_TEXT_CAP]u8
		want := format_formula(f, want_buf[:])
		got := format_tiles(tiles, 0, tiles.count - 1, got_buf[:])
		if !testing.expectf(t, got == want, "%q: tiles read %q, want %q", src, got, want) {
			return
		}
	}
	f, _ := parse_formula("p ∧ q")
	tiles := formula_tiles(f)
	buf: [SCOPE_TEXT_CAP]u8
	testing.expect_value(t, format_tiles(tiles, 2, 1, buf[:]), "")
	testing.expect_value(t, format_tiles(tiles, 2, 0, buf[:]), "")
	testing.expect_value(t, format_tiles(tiles, -1, 1, buf[:]), "")
	testing.expect_value(t, format_tiles(tiles, 0, tiles.count, buf[:]), "")
	small: [3]u8
	testing.expect_value(t, format_tiles(tiles, 0, tiles.count - 1, small[:]), "")
}

@(test)
given_a_tile_when_its_part_is_printed_then_it_reads_as_the_subformula :: proc(t: ^testing.T) {
	Case :: struct {
		src, tile: string,
		nth:       int,
		want:      string,
	}
	cases := [?]Case {
		{"(p ∨ q) ∧ r", "∨", 0, "p ∨ q"}, // its own brackets are left out
		{"(p ∨ q) ∧ r", "(", 0, "p ∨ q"},
		{"(p ∨ q) ∧ r", ")", 0, "p ∨ q"},
		{"(p ∨ q) ∧ r", "∧", 0, "(p ∨ q) ∧ r"}, // the root: every tile
		{"(p ∨ q) ∧ r", "r", 0, "r"},
		{"p ∧ (q ∧ r)", "∧", 1, "q ∧ r"},
		{"¬(p ∨ q) → r", "¬", 0, "¬(p ∨ q)"}, // a negation keeps its operand's brackets
		{"¬(p ∨ q) → r", "∨", 0, "p ∨ q"},
		{"p ↔ ¬¬q", "¬", 1, "¬q"},
		{"p ↔ ¬¬q", "¬", 0, "¬¬q"},
		{"(p → q) ∧ (⊤ ∨ ⊥)", "⊥", 0, "⊥"},
		{"(p → q) ∧ (⊤ ∨ ⊥)", "∧", 0, "(p → q) ∧ (⊤ ∨ ⊥)"}, // brackets of two operands stay
		{"(p → q) ∧ (⊤ ∨ ⊥)", "∨", 0, "⊤ ∨ ⊥"},
		{"s ∧ (p ∧ q ∨ p ∧ r)", "∨", 0, "p ∧ q ∨ p ∧ r"},
		{"s ∧ (p ∧ q ∨ p ∧ r)", "∧", 2, "p ∧ r"},
	}
	for c in cases {
		f, err := parse_formula(c.src)
		if !testing.expectf(t, err == .None, "%q parses", c.src) { return }
		tiles := formula_tiles(f)
		i := tile_index(&tiles, c.tile, c.nth)
		if !testing.expectf(t, i >= 0, "%q has tile %q #%d", c.src, c.tile, c.nth) { return }
		span, ok := part_span(f, tiles, tiles.items[i].node)
		if !testing.expectf(t, ok, "%q: %q #%d has a part", c.src, c.tile, c.nth) { return }
		buf: [SCOPE_TEXT_CAP]u8
		got := format_tiles(tiles, span[0], span[1], buf[:])
		if !testing.expectf(
			t,
			got == c.want,
			"%q, %q #%d: got %q, want %q",
			c.src,
			c.tile,
			c.nth,
			got,
			c.want,
		) {
			return
		}
	}
}

@(test)
given_no_node_when_its_part_is_asked_then_there_is_none :: proc(t: ^testing.T) {
	f, _ := parse_formula("p ∧ q")
	tiles := formula_tiles(f)
	_, ok := part_span(f, tiles, NO_FORMULA)
	testing.expect(t, !ok, "no node")
	_, ok = part_span(f, tiles, Formula_Id(f.count))
	testing.expect(t, !ok, "past the arena")
	_, ok = part_span(f, {}, f.root)
	testing.expect(t, !ok, "no tiles")
}

@(test)
given_two_nodes_when_asked_if_one_is_under_the_other_then_only_descendants_are :: proc(
	t: ^testing.T,
) {
	f, _ := parse_formula("¬(p ∨ q) ∧ r")
	tiles := formula_tiles(f)
	not_node := tiles.items[0].node // ¬
	or_node := tiles.items[tile_index(&tiles, "∨")].node
	p_node := tiles.items[tile_index(&tiles, "p")].node
	r_node := tiles.items[tile_index(&tiles, "r")].node
	testing.expect(t, subtree_has(f, f.root, p_node), "p is under the root")
	testing.expect(t, subtree_has(f, not_node, p_node), "p is under ¬, through ∨")
	testing.expect(t, subtree_has(f, or_node, or_node), "a node is in its own subtree")
	testing.expect(t, !subtree_has(f, not_node, r_node), "r is beside ¬, not under it")
	testing.expect(t, !subtree_has(f, p_node, or_node), "a parent is not under its child")
	testing.expect(t, !subtree_has(f, NO_FORMULA, p_node), "no node holds nothing")
	testing.expect(t, !subtree_has(f, Formula_Id(f.count), p_node), "past the arena")
}

@(test)
given_a_subformula_when_its_tiles_are_asked_then_its_own_brackets_are_included :: proc(
	t: ^testing.T,
) {
	f, _ := parse_formula("(p ∨ q) ∧ r")
	tiles := formula_tiles(f)
	or_node := tiles.items[tile_index(&tiles, "∨")].node
	span, ok := subtree_span(f, tiles, or_node)
	testing.expect(t, ok, "p ∨ q has tiles")
	testing.expect_value(t, span, [2]int{0, 4}) // ( p ∨ q )
	span, ok = subtree_span(f, tiles, f.root)
	testing.expect(t, ok, "the root has tiles")
	testing.expect_value(t, span, [2]int{0, tiles.count - 1})
	_, ok = subtree_span(f, tiles, NO_FORMULA)
	testing.expect(t, !ok, "no node")
	_, ok = subtree_span(f, {}, f.root)
	testing.expect(t, !ok, "no tiles")
}
