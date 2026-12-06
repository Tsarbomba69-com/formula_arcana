package features

import "../algebra"
import "../core"
import "../logic"
import "../shared"

// ============================================================================
// Variable themes: how a puzzle's variables look. Classic draws the letters
// themselves; every other theme draws an icon for each letter, a different
// object per variable (a puzzle has up to VARIABLE_ICON_COUNT). The icons
// replace the letters wherever a variable is written: tiles, goal, move
// names, notes, history, SCOPE, banners (see variable_icon_at for what
// counts as a variable in text).
//
// To add a theme: a value in core.Variable_Theme, an entry here, and its
// PNGs (scripts/make_variable_icons.py draws the prototype art). To try new
// art, replace a PNG (any square size).
// ============================================================================

VARIABLE_ICON_COUNT :: 6

Variable_Theme_Art :: struct {
	label: string,
	icons: [VARIABLE_ICON_COUNT]cstring, // nil for Classic
}

VARIABLE_THEMES := [core.Variable_Theme]Variable_Theme_Art {
	.Classic = {label = "Classic"},
	.Potions = {
		label = "Potion flasks",
		icons = {
			"assets/variables/potions_1.png",
			"assets/variables/potions_2.png",
			"assets/variables/potions_3.png",
			"assets/variables/potions_4.png",
			"assets/variables/potions_5.png",
			"assets/variables/potions_6.png",
		},
	},
	.Crystals = {
		label = "Crystals",
		icons = {
			"assets/variables/crystals_1.png",
			"assets/variables/crystals_2.png",
			"assets/variables/crystals_3.png",
			"assets/variables/crystals_4.png",
			"assets/variables/crystals_5.png",
			"assets/variables/crystals_6.png",
		},
	},
	.Scrolls = {
		label = "Scrolls",
		icons = {
			"assets/variables/scrolls_1.png",
			"assets/variables/scrolls_2.png",
			"assets/variables/scrolls_3.png",
			"assets/variables/scrolls_4.png",
			"assets/variables/scrolls_5.png",
			"assets/variables/scrolls_6.png",
		},
	},
	.Skulls = {
		label = "Skulls",
		icons = {
			"assets/variables/skulls_1.png",
			"assets/variables/skulls_2.png",
			"assets/variables/skulls_3.png",
			"assets/variables/skulls_4.png",
			"assets/variables/skulls_5.png",
			"assets/variables/skulls_6.png",
		},
	},
	.Orbs = {
		label = "Orbs",
		icons = {
			"assets/variables/orbs_1.png",
			"assets/variables/orbs_2.png",
			"assets/variables/orbs_3.png",
			"assets/variables/orbs_4.png",
			"assets/variables/orbs_5.png",
			"assets/variables/orbs_6.png",
		},
	},
	.Candles = {
		label = "Candles",
		icons = {
			"assets/variables/candles_1.png",
			"assets/variables/candles_2.png",
			"assets/variables/candles_3.png",
			"assets/variables/candles_4.png",
			"assets/variables/candles_5.png",
			"assets/variables/candles_6.png",
		},
	},
	.Keys = {
		label = "Keys",
		icons = {
			"assets/variables/keys_1.png",
			"assets/variables/keys_2.png",
			"assets/variables/keys_3.png",
			"assets/variables/keys_4.png",
			"assets/variables/keys_5.png",
			"assets/variables/keys_6.png",
		},
	},
	.Moons = {
		label = "Moons",
		icons = {
			"assets/variables/moons_1.png",
			"assets/variables/moons_2.png",
			"assets/variables/moons_3.png",
			"assets/variables/moons_4.png",
			"assets/variables/moons_5.png",
			"assets/variables/moons_6.png",
		},
	},
	.Runes = {
		label = "Runes",
		icons = {
			"assets/variables/runes_1.png",
			"assets/variables/runes_2.png",
			"assets/variables/runes_3.png",
			"assets/variables/runes_4.png",
			"assets/variables/runes_5.png",
			"assets/variables/runes_6.png",
		},
	},
}

// The icons a screen draws its puzzle's variables with. letters[i] is drawn
// as textures[i]; a letter past `count` stays a letter. Not `loaded` (Classic,
// missing art, no loader): every letter stays a letter.
Variable_Icons :: struct {
	loaded:   bool,
	textures: [VARIABLE_ICON_COUNT]shared.Texture_Id,
	letters:  [VARIABLE_ICON_COUNT]u8,
	count:    int,
}

// The icons of `theme`, loaded through ctx; not `loaded` for Classic, without
// a loader, or when any icon fails to load (a theme is all icons or none).
// No letters are assigned yet (assign_variable_letters).
load_variable_icons :: proc(ctx: ^Context, theme: core.Variable_Theme) -> (icons: Variable_Icons) {
	if theme == .Classic || ctx.load_texture == nil { return }
	for path, slot in VARIABLE_THEMES[theme].icons {
		texture, ok := ctx.load_texture(path)
		if !ok { return {} }
		icons.textures[slot] = texture
	}
	icons.loaded = true
	return
}

// Gives `puzzle`'s variables the icons in alphabetical order: an inferred-goal
// puzzle's single letter (none for arithmetic), a LOGIC puzzle's letters in
// its start and goal together. Letters past VARIABLE_ICON_COUNT stay letters.
assign_variable_letters :: proc(icons: ^Variable_Icons, puzzle: Puzzle) {
	icons.count = 0
	if !goal_is_authored(puzzle.category) {
		start, err := parse_puzzle_start(puzzle)
		if err != .None { return }
		if name, ok := algebra.variable_name(start); ok {
			icons.letters[0] = name
			icons.count = 1
		}
		return
	}
	letters: logic.Var_Set
	if f, err := logic.parse_formula(puzzle.start); err == .None { letters |= logic.variables(f) }
	if f, err := logic.parse_formula(puzzle.goal); err == .None { letters |= logic.variables(f) }
	for letter in letters {
		if icons.count == VARIABLE_ICON_COUNT { break }
		icons.letters[icons.count] = u8(letter)
		icons.count += 1
	}
}

// The icon for text[i] when it is a variable: one of the puzzle's letters
// standing alone, neither next to another letter nor to an apostrophe, so
// "2x", "−x" and "x = 7" are variables and the x of "Next" is not.
variable_icon_at :: proc(
	icons: ^Variable_Icons,
	text: string,
	i: int,
) -> (
	shared.Texture_Id,
	bool,
) {
	if icons == nil || !icons.loaded || i < 0 || i >= len(text) { return {}, false }
	if i > 0 && variable_joins(text[i - 1]) { return {}, false }
	if i + 1 < len(text) && variable_joins(text[i + 1]) { return {}, false }
	for letter, slot in icons.letters[:icons.count] {
		if text[i] == letter { return icons.textures[slot], true }
	}
	return {}, false
}

// Whether text has any variable icon in it.
variable_icons_in :: proc(icons: ^Variable_Icons, text: string) -> bool {
	if icons == nil || !icons.loaded { return false }
	for i in 0 ..< len(text) {
		if _, ok := variable_icon_at(icons, text, i); ok { return true }
	}
	return false
}

// A neighbour that makes a letter part of a word.
@(private = "file")
variable_joins :: proc(c: u8) -> bool {
	return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '\''
}
