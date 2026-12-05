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
formula_tiles :: proc(f: Formula) -> Tile_List {
	// TODO(logic chunk 10)
	return {}
}
