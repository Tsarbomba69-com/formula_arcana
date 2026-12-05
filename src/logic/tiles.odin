package logic

// A formula as the row of tiles the player sees and clicks. Tiles read exactly
// like format_formula's text, and each one names the subformula that clicking
// it selects, so every subformula can be selected through some tile.

// One tile per node, plus a pair per bracket the printer writes.
MAX_TILES :: MAX_NODES * 3

Tile_Kind :: enum {
	Letter, // p
	Constant, // ⊤ ⊥
	Negation, // ¬
	Connective, // ∧ ∨ → ↔
	Open, // (
	Close, // )
}

Tile :: struct {
	kind: Tile_Kind,
	text: string, // the bare symbol, no spaces: "p", "¬", "∧", "("; static, safe to keep
	// What clicking the tile selects:
	//   Letter / Constant   that letter or constant
	//   Negation            the negation (¬ and everything it applies to)
	//   Connective          the whole binary subformula it joins
	//   Open / Close        the bracketed subformula (both brackets the same)
	node: Formula_Id,
}

Tile_List :: struct {
	items: [MAX_TILES]Tile,
	count: int,
}

// The tiles of `f`, left to right, in the order and grouping format_formula
// prints: joining their texts, with one space either side of each Connective,
// gives exactly format_formula's text. Empty for an empty formula.
formula_tiles :: proc(f: Formula) -> (tiles: Tile_List) {
	f := f
	if !has_node(&f, f.root) { return }
	add_tiles(&tiles, &f, f.root, 0, 0)
	return
}

// Letters as static one-byte strings, so a tile's text can point into it.
@(private = "file")
LETTERS := "abcdefghijklmnopqrstuvwxyz"

@(private = "file")
CONNECTIVE_TEXT := [Connective]string {
	.And     = "∧",
	.Or      = "∨",
	.Implies = "→",
	.Iff     = "↔",
}

@(private = "file")
push_tile :: proc(tiles: ^Tile_List, tile: Tile) {
	if tiles.count >= MAX_TILES { return }
	tiles.items[tiles.count] = tile
	tiles.count += 1
}

// Walks the tree as write_node in printer.odin does, with the same brackets.
@(private = "file")
add_tiles :: proc(tiles: ^Tile_List, f: ^Formula, id: Formula_Id, min_strength, depth: int) {
	if !has_node(f, id) || depth > MAX_NODES { return }
	bracket := needs_brackets(f, id, min_strength)
	if bracket { push_tile(tiles, {kind = .Open, text = "(", node = id}) }
	switch n in f.nodes[id] {
	case Var:
		i := int(n.name - 'a')
		if i >= 0 && i < len(LETTERS) {
			push_tile(tiles, {kind = .Letter, text = LETTERS[i:i + 1], node = id})
		}
	case Const: push_tile(tiles, {kind = .Constant, text = n.value ? "⊤" : "⊥", node = id})
	case Not:
		push_tile(tiles, {kind = .Negation, text = "¬", node = id})
		add_tiles(tiles, f, n.operand, ATOM_STRENGTH, depth + 1)
	case Bin:
		left_min, right_min := operand_minimums(n.op)
		add_tiles(tiles, f, n.left, left_min, depth + 1)
		push_tile(tiles, {kind = .Connective, text = CONNECTIVE_TEXT[n.op], node = id})
		add_tiles(tiles, f, n.right, right_min, depth + 1)
	}
	if bracket { push_tile(tiles, {kind = .Close, text = ")", node = id}) }
}
