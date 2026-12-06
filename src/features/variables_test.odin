package features

import "../core"
import "../shared"
import "core:os"
import "core:strings"
import "core:testing"

// Fakes record into thread-locals: tests run on several threads at once.
@(private = "file", thread_local)
g_loads: int
@(private = "file", thread_local)
g_fail_path: cstring // this icon "fails to load"

// Texture ids that say which icon they are: theme × 10 + slot + 1.
@(private = "file")
fake_load_icon :: proc(path: cstring) -> (shared.Texture_Id, bool) {
	g_loads += 1
	for art, theme in VARIABLE_THEMES {
		for icon, slot in art.icons {
			if icon == path { return icon_id(theme, slot), path != g_fail_path }
		}
	}
	return shared.INVALID_TEXTURE_ID, false
}

@(private = "file")
icon_id :: proc(theme: core.Variable_Theme, slot: int) -> shared.Texture_Id {
	return shared.Texture_Id(int(theme) * 10 + slot + 1)
}

@(private = "file")
icon_ctx :: proc() -> Context {
	g_loads = 0
	g_fail_path = nil
	return Context{load_texture = fake_load_icon}
}

// ============================================================================
// Feature: the variable themes
//   Rule: Classic draws letters; every other theme has VARIABLE_ICON_COUNT
//         different icons on disk, so each variable of a puzzle (LOGIC has
//         up to six) is a different object.
// ============================================================================

@(test)
given_the_theme_catalog_when_checked_then_every_icon_theme_has_its_own_art_on_disk :: proc(
	t: ^testing.T,
) {
	seen := make(map[cstring]bool, context.temp_allocator)
	for art, theme in VARIABLE_THEMES {
		testing.expectf(t, art.label != "", "%v has a label", theme)
		for icon, slot in art.icons {
			if theme == .Classic {
				testing.expect(t, icon == nil, "Classic draws letters: no art")
				continue
			}
			if !testing.expectf(t, icon != nil, "%v icon %d has a path", theme, slot) { continue }
			testing.expectf(t, !seen[icon], "%v icon %d (%s) is used twice", theme, slot, icon)
			seen[icon] = true
			// Paths are relative to the repository root (the game's working
			// folder). Resolve them from this file, not from wherever the
			// tests run (an editor's test runner starts in the package).
			on_disk, _ := os.join_path(
				{#directory, "..", "..", string(icon)},
				context.temp_allocator,
			)
			testing.expectf(t, os.exists(on_disk), "%s is on disk", on_disk)
		}
	}
}

@(test)
given_a_theme_when_its_icons_load_then_they_are_ready_and_classic_loads_nothing :: proc(
	t: ^testing.T,
) {
	ctx := icon_ctx()
	icons := load_variable_icons(&ctx, .Keys)
	testing.expect(t, icons.loaded, "the keys load")
	for slot in 0 ..< VARIABLE_ICON_COUNT {
		testing.expect_value(t, icons.textures[slot], icon_id(.Keys, slot))
	}

	ctx = icon_ctx()
	classic := load_variable_icons(&ctx, .Classic)
	testing.expect(t, !classic.loaded, "Classic has no icons")
	testing.expect_value(t, g_loads, 0)

	// One missing icon: letters everywhere, not a mix of icons and letters.
	ctx = icon_ctx()
	g_fail_path = VARIABLE_THEMES[.Orbs].icons[3]
	broken := load_variable_icons(&ctx, .Orbs)
	testing.expect(t, !broken.loaded, "a theme with a missing icon falls back to letters")

	// No loader (the bot, headless tests): letters.
	none := Context{}
	testing.expect(t, !load_variable_icons(&none, .Skulls).loaded, "no loader, no icons")
}

// ============================================================================
// Feature: which letter is which icon
//   Rule: a puzzle's variables take the icons in alphabetical order: ALGEBRA's
//         single letter the first, LOGIC's p, q, r the first three (its start
//         and goal together). Arithmetic has none.
// ============================================================================

@(private = "file")
letters_of :: proc(start, goal: string, category: Category) -> string {
	icons: Variable_Icons
	assign_variable_letters(&icons, Puzzle{start = start, goal = goal, category = category})
	return strings.clone(string(icons.letters[:icons.count]), context.temp_allocator)
}

@(test)
given_a_puzzle_when_its_variables_are_assigned_then_they_take_the_icons_in_order :: proc(
	t: ^testing.T,
) {
	testing.expect_value(t, letters_of("3(x − 4) + 8 = 2x + 17", "", .Algebra), "x")
	testing.expect_value(t, letters_of("2y = 8", "", .Algebra), "y")
	testing.expect_value(t, letters_of("2 + 3 × 4", "", .Arithmetic), "")
	testing.expect_value(t, letters_of("q ∧ (p ∨ ¬p)", "q", .Logic), "pq")
	testing.expect_value(t, letters_of("r → q", "¬q → ¬r ∨ s", .Logic), "qrs")
	// More letters than icons: the first ones get icons, the rest stay letters.
	testing.expect_value(
		t,
		letters_of("a ∧ b ∧ c ∧ d ∧ e ∧ f", "f ∧ g", .Logic),
		"abcdef",
	)
}

// ============================================================================
// Feature: finding the variables in text
//   Rule: a variable is one of the puzzle's letters standing alone: not next
//         to another letter or an apostrophe, so words keep their letters.
//         "2x", "−x", "(x" and "x = 7" are variables; "Next", "Xbox" (another
//         case) and "Morgan's" are not. Letters without an icon stay letters.
// ============================================================================

@(private = "file")
marked :: proc(text: string, letters: string) -> string {
	icons := Variable_Icons {
		loaded = true,
	}
	for c, i in transmute([]u8)letters {
		icons.letters[i] = c
		icons.textures[i] = shared.Texture_Id(i + 1)
	}
	icons.count = len(letters)
	out := strings.builder_make(context.temp_allocator)
	for i := 0; i < len(text); i += 1 {
		if id, ok := variable_icon_at(&icons, text, i); ok {
			strings.write_byte(&out, '#')
			strings.write_byte(&out, u8('0' + int(id)))
		} else {
			strings.write_byte(&out, text[i])
		}
	}
	return strings.to_string(out)
}

@(test)
given_text_when_scanned_then_only_lone_puzzle_letters_are_variables :: proc(t: ^testing.T) {
	cases := [?]struct {
		text, letters, want: string,
	} {
		{"Subtract 2x", "x", "Subtract 2#1"},
		{"x = 7/2", "x", "#1 = 7/2"},
		{"3(x − 4) becomes 3x − 12.", "x", "3(#1 − 4) becomes 3#1 − 12."},
		{"−x", "x", "−#1"},
		{"Next mixed Xbox", "x", "Next mixed Xbox"},
		{"p ∧ q → r", "pq", "#1 ∧ #2 → r"},
		{"De Morgan's law", "s", "De Morgan's law"},
		{"Isolate x.", "x", "Isolate #1."},
		{"x", "x", "#1"},
		{"", "x", ""},
	}
	for c in cases {
		testing.expectf(
			t,
			marked(c.text, c.letters) == c.want,
			"%q with %q: %q, want %q",
			c.text,
			c.letters,
			marked(c.text, c.letters),
			c.want,
		)
	}
	// Not loaded (Classic): nothing is a variable icon.
	classic := Variable_Icons {
		count = 1,
		letters = {0 = 'x'},
	}
	_, found := variable_icon_at(&classic, "2x", 1)
	testing.expect(t, !found, "Classic keeps its letters")
}

// ============================================================================
// Feature: drawing variables as icons
//   Rule: in a laid-out line, each variable is an icon piece one line high
//         (VARIABLE_ICON_SIZE) between the text around it, fractions still
//         stack beside it; gp_text and gp_math_text draw the icons with the
//         text's opacity, and with letters (Classic) nothing changes.
// ============================================================================

@(private = "file")
SIZE :: f32(40)

@(private = "file")
two_icons :: proc() -> Variable_Icons {
	return {loaded = true, textures = {0 = 7, 1 = 8}, letters = {0 = 'p', 1 = 'x'}, count = 2}
}

@(test)
given_a_line_with_a_variable_when_laid_out_then_the_letter_is_an_icon_piece :: proc(
	t: ^testing.T,
) {
	icons := two_icons()
	l := math_layout(nil, 1, "2x + 1", SIZE, {}, &icons)
	if !testing.expect_value(t, l.count, 3) { return }
	lead, icon, rest := l.pieces[0], l.pieces[1], l.pieces[2]
	testing.expect_value(t, lead.text, "2")
	testing.expect_value(t, icon.kind, Math_Piece_Kind.Icon)
	testing.expect_value(t, icon.icon, shared.Texture_Id(8))
	testing.expect_value(t, icon.w, SIZE * (VARIABLE_ICON_SIZE + 2 * VARIABLE_ICON_SPACE))
	testing.expect_value(t, rest.text, " + 1")
	testing.expect(t, lead.x + lead.w <= icon.x && icon.x + icon.w <= rest.x, "in order")
	testing.expect_value(t, l.width, rest.x + rest.w)
	testing.expect_value(t, l.icons, 1)

	// Fractions still stack beside an icon; unstacked, the fraction stays inline.
	stacked := math_layout(nil, 1, "x = 7/2", SIZE, {}, &icons)
	testing.expect_value(t, stacked.fractions, 1)
	testing.expect_value(t, stacked.pieces[0].kind, Math_Piece_Kind.Icon)
	inline := math_layout(nil, 1, "x = 7/2", SIZE, {}, &icons, stack_fractions = false)
	testing.expect_value(t, inline.fractions, 0)
	testing.expect_value(t, inline.count, 2)
	testing.expect_value(t, inline.pieces[1].text, " = 7/2")

	// Without icons the line is laid out as before.
	plain := math_layout(nil, 1, "2x + 1", SIZE, {})
	testing.expect_value(t, plain.count, 1)
	testing.expect_value(t, plain.icons, 0)
}

@(private = "file")
Drawn :: struct {
	texts:    [dynamic]string,
	textures: [dynamic]shared.Texture_Id,
	tints:    [dynamic]shared.Color,
}

@(private = "file", thread_local)
g_drawn: Drawn

@(private = "file")
drawing_painter :: proc(icons: ^Variable_Icons) -> Painter {
	g_drawn = {
		texts    = make([dynamic]string, context.temp_allocator),
		textures = make([dynamic]shared.Texture_Id, context.temp_allocator),
		tints    = make([dynamic]shared.Color, context.temp_allocator),
	}
	return Painter {
		r = {
			measure_text = fake_measure,
			draw_text = proc(
				text: string,
				_: shared.Vec2,
				_: i32,
				_: shared.Color,
				_: shared.Font_Id,
			) {
				append(&g_drawn.texts, strings.clone(text, context.temp_allocator))
			},
			fill_rect = proc(_: shared.Rect, _: shared.Color) {  },
			draw_texture = proc(id: shared.Texture_Id, _: shared.Rect, tint: shared.Color) {
				append(&g_drawn.textures, id)
				append(&g_drawn.tints, tint)
			},
		},
		scale = 1,
		size = {1440, 900},
		variables = icons,
	}
}

@(test)
given_a_painter_with_icons_when_text_is_drawn_then_variables_are_icons_with_the_text_s_opacity :: proc(
	t: ^testing.T,
) {
	icons := two_icons()
	v := drawing_painter(&icons)
	faded := shared.Color{10, 20, 30, 128}
	gp_text(&v, "Subtract 2x", 100, 100, 20, faded, {})
	testing.expect_value(t, len(g_drawn.textures), 1)
	if len(g_drawn.textures) == 1 {
		testing.expect_value(t, g_drawn.textures[0], shared.Texture_Id(8))
		testing.expect_value(t, g_drawn.tints[0], shared.Color{255, 255, 255, 128})
	}
	testing.expect_value(t, len(g_drawn.texts), 1)
	if len(g_drawn.texts) == 1 { testing.expect_value(t, g_drawn.texts[0], "Subtract 2") }
	// Measuring and fitting count the icon, not the letter.
	testing.expect_value(
		t,
		gp_measure(&v, "2x", 20, {}),
		math_layout(fake_measure, 1, "2x", 20, {}, &icons).width,
	)

	v = drawing_painter(&icons)
	gp_math_text(&v, "p ∧ x = 1/2", 100, 100, 20, GP_TEXT, {})
	testing.expect_value(t, len(g_drawn.textures), 2)

	// Classic: the letters, unchanged.
	v = drawing_painter(nil)
	gp_text(&v, "Subtract 2x", 100, 100, 20, GP_TEXT, {})
	testing.expect_value(t, len(g_drawn.textures), 0)
	testing.expect_value(t, len(g_drawn.texts), 1)
	if len(g_drawn.texts) == 1 { testing.expect_value(t, g_drawn.texts[0], "Subtract 2x") }
}

// ============================================================================
// Feature: the puzzle screens draw the chosen theme
//   Rule: a screen opened with a theme draws its puzzle's variables with that
//         theme's icons, in the letters' order: the Transformation screen's x
//         is the first icon, LOGIC's p and q the first two. Classic draws
//         none, nor does a screen whose icons fail to load.
// ============================================================================

@(private = "file")
screen_ctx :: proc(theme: core.Variable_Theme) -> Context {
	ctx := icon_ctx()
	ctx.config.variables = theme
	ctx.viewport = shared.viewport_of(1440, 900)
	ctx.renderer = {
		measure_text = fake_measure,
		draw_text = proc(
			_: string,
			_: shared.Vec2,
			_: i32,
			_: shared.Color,
			_: shared.Font_Id,
		) {  },
		fill_rect = proc(_: shared.Rect, _: shared.Color) {  },
		outline_rect = proc(_: shared.Rect, _: f32, _: shared.Color) {  },
		draw_texture = proc(id: shared.Texture_Id, _: shared.Rect, _: shared.Color) {
			append(&g_drawn.textures, id)
		},
		begin_clip = proc(_: shared.Rect) {  },
		end_clip = proc() {  },
	}
	g_drawn.textures = make([dynamic]shared.Texture_Id, context.temp_allocator)
	return ctx
}

@(private = "file")
first_of :: proc(category: Category) -> Puzzle {
	for p in PUZZLES {
		if p.category == category { return p }
	}
	return {}
}

@(private = "file")
drew :: proc(id: shared.Texture_Id) -> bool {
	for d in g_drawn.textures {
		if d == id { return true }
	}
	return false
}

@(test)
given_a_theme_when_a_puzzle_screen_draws_then_its_variables_are_that_theme_s_icons :: proc(
	t: ^testing.T,
) {
	ctx := screen_ctx(.Potions)
	algebra_screen := init_gameplay(&ctx, first_of(.Algebra), run_info_for({}))
	draw_gameplay(&algebra_screen, ctx)
	testing.expect(t, drew(icon_id(.Potions, 0)), "x is the first flask")
	testing.expect(t, !drew(icon_id(.Potions, 1)), "an ALGEBRA puzzle has one variable")

	ctx = screen_ctx(.Runes)
	logic_screen := init_logic_gameplay(&ctx, first_of(.Logic), run_info_for({}))
	draw_logic_gameplay(&logic_screen, ctx)
	testing.expect(t, drew(icon_id(.Runes, 0)), "p is the first rune")
	testing.expect(t, drew(icon_id(.Runes, 1)), "q is the second rune")

	for theme in ([2]core.Variable_Theme{.Classic, .Moons}) {
		ctx = screen_ctx(theme)
		if theme == .Moons { g_fail_path = VARIABLE_THEMES[.Moons].icons[0] }
		plain := init_gameplay(&ctx, first_of(.Algebra), run_info_for({}))
		draw_gameplay(&plain, ctx)
		testing.expectf(t, len(g_drawn.textures) == 0, "%v: letters, no icons", theme)
	}
}

@(test)
given_a_theme_when_puzzle_selection_draws_then_each_card_s_goal_uses_its_own_icons :: proc(
	t: ^testing.T,
) {
	ctx := screen_ctx(.Candles)
	state := init_puzzle_select(&ctx, .Normal)
	draw_puzzle_select(&state, ctx)
	// ALGEBRA goals ("x = 7") and LOGIC ones ("¬p ∨ ¬q") show their letters'
	// candles; arithmetic goals are numbers.
	testing.expect(t, drew(icon_id(.Candles, 0)), "x and p are the first candle")
	testing.expect(t, drew(icon_id(.Candles, 1)), "q is the second candle")
	wanted := 0
	for puzzle in PUZZLES {
		icons := Variable_Icons {
			loaded = true,
		}
		assign_variable_letters(&icons, puzzle)
		buf: [128]u8
		goal := puzzle_goal(puzzle, buf[:])
		for i in 0 ..< len(goal) {
			if _, ok := variable_icon_at(&icons, goal, i); ok { wanted += 1 }
		}
	}
	testing.expect_value(t, len(g_drawn.textures), wanted)

	ctx = screen_ctx(.Classic)
	plain := init_puzzle_select(&ctx, .Normal)
	draw_puzzle_select(&plain, ctx)
	testing.expect_value(t, len(g_drawn.textures), 0)
}
