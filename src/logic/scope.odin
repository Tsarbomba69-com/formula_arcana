package logic

import "../engine"

// ============================================================================
// The text of what a tile selects, for the screen's "SCOPE: …" line: the
// subformula a tile names, printed from the tiles with the printer's spacing,
// so it reads as format_formula prints it. algebra/scope.odin does the same
// for equations; both space operators with engine.write_spaced.
// ============================================================================

// Room for the text of any part of a formula the game can show.
SCOPE_TEXT_CAP :: LABEL_CAP * 2

// Tiles lo ..= hi of `tiles`, spaced as format_formula spaces them: one space
// either side of a connective, none anywhere else ("¬p ∨ (q ∧ r)"). The whole
// list prints exactly as format_formula. The result aliases `buf`; empty when
// the range is empty or out of bounds, or `buf` is too small.
format_tiles :: proc(tiles: Tile_List, lo, hi: int, buf: []u8) -> string {
	tiles := tiles
	if lo < 0 || hi >= tiles.count || lo > hi { return "" }
	w := engine.Writer {
		buf = buf,
	}
	for tile in tiles.items[lo:hi + 1] {
		engine.write_spaced(&w, tile.text, tile.kind == .Connective)
	}
	if w.overflow { return "" }
	return engine.writer_text(&w)
}

// Whether `node` is `at` or lies under it in `f`. False when `at` is not a
// node of `f`.
subtree_has :: proc(f: Formula, at, node: Formula_Id) -> bool {
	f := f
	return scope_subtree_has(&f, at, node, 0)
}

// The first and last tile of subformula `root` of `f` (as formula_tiles(f)
// gives them), its own brackets included: in "(p ∨ q) ∧ r" the part p ∨ q
// spans "(p ∨ q)". ok == false when `root` is not a node of `f` or has no tile.
subtree_span :: proc(f: Formula, tiles: Tile_List, root: Formula_Id) -> (span: [2]int, ok: bool) {
	f, tiles := f, tiles
	span = {-1, -1} // a root outside the arena matches no tile
	for tile, i in tiles.items[:tiles.count] {
		if !scope_subtree_has(&f, root, tile.node, 0) { continue }
		if span[0] < 0 { span[0] = i }
		span[1] = i
	}
	if span[0] < 0 { return {}, false }
	return span, true
}

// The tiles of subformula `part` of `f` (as formula_tiles(f) gives them),
// without the brackets around `part` itself: in "(p ∨ q) ∧ r" the part p ∨ q
// spans "p ∨ q". The root spans every tile. ok == false when `part` is not a
// node of `f` or has no tile.
part_span :: proc(f: Formula, tiles: Tile_List, part: Formula_Id) -> (span: [2]int, ok: bool) {
	tiles := tiles
	span = subtree_span(f, tiles, part) or_return
	// Leave out the brackets around the part itself.
	first, last := tiles.items[span[0]], tiles.items[span[1]]
	if first.kind == .Open && first.node == part && last.kind == .Close && last.node == part {
		span += {1, -1}
	}
	return span, true
}

@(private = "file")
scope_subtree_has :: proc(f: ^Formula, at, node: Formula_Id, depth: int) -> bool {
	if !has_node(f, at) || depth > MAX_NODES { return false }
	if at == node { return true }
	#partial switch n in f.nodes[at] {
	case Not: return scope_subtree_has(f, n.operand, node, depth + 1)
	case Bin:
		return(
				scope_subtree_has(f, n.left, node, depth + 1) ||
				scope_subtree_has(f, n.right, node, depth + 1) \
			)
	}
	return false
}
