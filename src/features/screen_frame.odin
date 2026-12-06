package features

import "../algebra"
import "../core"
import "../logic"
import "../shared"

// ============================================================================
// The frame both puzzle screens share (the Transformation screen and LOGIC):
// the puzzle and run, clock and pause, the fit to the window, the UI tree
// with its move cards and five buttons, the moves and history panels' scroll,
// fonts and background. Each screen embeds one (`using frame: Screen_Frame`)
// and keeps only what is its own: the workspace, tiles, selection, animation.
//
// These procedures are mechanics. Each screen still decides when they apply
// (the Transformation screen scrolls while paused, LOGIC does not) and what an
// activated node does. Everything is in design units unless it says pixels.
// ============================================================================

// Guards the design-unit division against a zero scale (a minimised window).
SCREEN_MIN_SCALE :: f32(0.001)

// Most move cards either screen shows at once.
SCREEN_MAX_CARDS :: max(algebra.MAX_MOVES, logic.MAX_MOVES)

// What a node does, as a tag on its core.Button. The node index alone decides
// what activating it does; the tag names it for debugging and tools.
Screen_Action :: enum int {
	None,
	Tile, // a formula tile: selects what it names
	Move_Card, // a valid-move card: puts the cursor on that move
	Apply,
	Undo,
	Restart,
	Hint,
	Pause,
	Category_Tab, // the Transformation screen's move filters
}

Screen_Frame :: struct {
	puzzle:           Puzzle,
	run:              Run_Info,
	elapsed:          f32, // seconds; frozen while paused or solved
	paused:           bool,
	viewport:         shared.Viewport,
	tree:             core.UI_Tree,
	ix:               core.Interaction,

	// Nodes, rebuilt with the tree after every change.
	move_nodes:       [SCREEN_MAX_CARDS]int, // index == the workspace's move index
	move_node_count:  int,
	moves_scroll_y:   f32, // the moves panel scrolls when its cards overflow
	history_scroll_y: f32, // and so does the history
	apply_node:       int,
	undo_node:        int,
	restart_node:     int,
	hint_node:        int,
	pause_node:       int,

	// Visuals
	fonts:            Gameplay_Fonts,
	variables:        Variable_Icons, // the puzzle's variables in the chosen theme
	background:       shared.Texture_Id,
	measure:          shared.Measure_Text, // kept so updates can rebuild the tree
	design:           shared.Vec2, // window size in design units
	origin_x:         f32, // left margin that centres the DESIGN_W-wide content
}

// Loads the UI, display and mono fonts, the background, and the variable
// icons of the config's theme (with f.puzzle's letters) through `ctx`. The
// UI font falls back to the renderer's default, the others to the UI font; a
// missing background stays unset, missing icons leave letters. The math
// fonts are left to the screen.
load_screen_assets :: proc(f: ^Screen_Frame, ctx: ^Context) {
	f.variables = load_variable_icons(ctx, ctx.config.variables)
	assign_variable_letters(&f.variables, f.puzzle)
	f.fonts.ui = gp_load_font(ctx, GP_FONT_UI_PATH, shared.INVALID_FONT_ID)
	f.fonts.display = gp_load_font(ctx, GP_FONT_DISPLAY_PATH, f.fonts.ui)
	f.fonts.mono = gp_load_font(ctx, GP_FONT_MONO_PATH, f.fonts.ui)
	if ctx.load_texture != nil {
		if texture, ok := ctx.load_texture(GP_BACKGROUND_PATH); ok { f.background = texture }
	}
}

// Starts a layout: fits the frame to ctx's viewport (design size, and
// origin_x centring the DESIGN_W-wide content), keeps ctx's measure, and
// empties the tree and the card list. Scroll offsets are kept; adding the
// cards and clamp_screen_history bring them back in range.
begin_screen_layout :: proc(f: ^Screen_Frame, ctx: ^Context) {
	f.viewport = ctx.viewport
	f.design = ctx.viewport.size / max(ctx.viewport.scale, SCREEN_MIN_SCALE)
	f.origin_x = max((f.design.x - shared.DESIGN_W) / 2, 0)
	f.measure = ctx.renderer.measure_text
	f.tree = {}
	f.move_node_count = 0
}

// Adds the five buttons, in this order: APPLY, UNDO LAST, RESTART, HINT and
// pause, placed at gp_rect_apply, _undo, _restart, _hint and _pause.
add_screen_buttons :: proc(f: ^Screen_Frame) {
	button :: proc(f: ^Screen_Frame, action: Screen_Action, rect: shared.Rect) -> int {
		node := core.ui_add(&f.tree, core.Button{action = int(action)})
		f.tree.nodes[node].rect = rect
		return node
	}
	ox := f.origin_x
	f.apply_node = button(f, .Apply, gp_rect_apply(ox))
	f.undo_node = button(f, .Undo, gp_rect_undo(ox))
	f.restart_node = button(f, .Restart, gp_rect_restart(ox))
	f.hint_node = button(f, .Hint, gp_rect_hint(ox))
	f.pause_node = button(f, .Pause, gp_rect_pause(ox))
}

// Adds `count` move cards (at most SCREEN_MAX_CARDS), placed by
// gp_move_card_rect, clamps the moves scroll to their height and scrolls the
// cards' nodes by it.
add_screen_cards :: proc(f: ^Screen_Frame, count: int) {
	n := clamp(count, 0, SCREEN_MAX_CARDS)
	for i in 0 ..< n {
		node := core.ui_add(&f.tree, core.Button{action = int(Screen_Action.Move_Card)})
		f.tree.nodes[node].rect = gp_move_card_rect(f.origin_x, i, n)
		f.move_nodes[i] = node
	}
	f.move_node_count = n
	f.moves_scroll_y = clamp(f.moves_scroll_y, 0, max_moves_scroll(f))
	core.ui_scroll_nodes_by(&f.tree, f.move_nodes[:n], f.moves_scroll_y)
}

// Clamps the history scroll to a history of `entries` entries.
clamp_screen_history :: proc(f: ^Screen_Frame, entries: int) {
	f.history_scroll_y = clamp(f.history_scroll_y, 0, max_history_scroll(f, entries))
}

// How far the moves panel scrolls: its cards' height past the panel, or 0.
max_moves_scroll :: proc(f: ^Screen_Frame) -> f32 {
	return max(gp_moves_content_height(f.move_node_count) - gp_moves_view_rect(f.origin_x).h, 0)
}

// How far the history panel scrolls with `entries` entries, or 0.
max_history_scroll :: proc(f: ^Screen_Frame, entries: int) -> f32 {
	return max(gp_history_content_height(entries) - gp_history_view_rect(f.origin_x).h, 0)
}

// Whether `node` is one of the move cards.
is_card_node :: proc(f: ^Screen_Frame, node: int) -> bool {
	for card in f.move_nodes[:f.move_node_count] {
		if card == node { return true }
	}
	return false
}

// A real-pixel position (a Mouse_Input's) in design units.
scale_to_design :: proc(f: ^Screen_Frame, position: shared.Vec2) -> shared.Vec2 {
	return position / max(f.viewport.scale, SCREEN_MIN_SCALE)
}

// The mouse wheel at `position`: scrolls the panel under it by GP_SCROLL_STEP
// per notch, the moves panel (with its cards' nodes) or the history panel
// (`entries` long), each clamped to [0, its max]. Anywhere else, nothing.
scroll_screen_panels :: proc(f: ^Screen_Frame, position: shared.Vec2, wheel: f32, entries: int) {
	if shared.contains_point(gp_moves_view_rect(f.origin_x), position) {
		previous := f.moves_scroll_y
		f.moves_scroll_y = clamp(f.moves_scroll_y - wheel * GP_SCROLL_STEP, 0, max_moves_scroll(f))
		core.ui_scroll_nodes_by(
			&f.tree,
			f.move_nodes[:f.move_node_count],
			f.moves_scroll_y - previous,
		)
	} else if shared.contains_point(gp_history_view_rect(f.origin_x), position) {
		f.history_scroll_y = clamp(
			f.history_scroll_y - wheel * GP_SCROLL_STEP,
			0,
			max_history_scroll(f, entries),
		)
	}
}

// Hover, press and release over the tree's buttons. A move card scrolled out
// of the moves panel is not hit. A press focuses the button. Returns the node
// to activate when a press and a release land on the same button; ok == false
// otherwise.
track_screen_pointer :: proc(
	f: ^Screen_Frame,
	input: shared.Mouse_Input,
	position: shared.Vec2,
) -> (
	node: int,
	ok: bool,
) {
	hit, over := core.ui_button_at(&f.tree, position)
	if over &&
	   is_card_node(f, hit) &&
	   !shared.contains_point(gp_moves_view_rect(f.origin_x), position) {
		over = false
	}
	if over { f.ix.hover = hit } else { f.ix.hover = nil }
	if input.pressed && over { f.ix.pressed = hit; f.ix.focus = hit }
	if input.released {
		if pressed, was := f.ix.pressed.?; was {
			f.ix.pressed = nil
			if over && hit == pressed { return hit, true }
		}
	}
	return
}

// Advances the puzzle clock by `dt` seconds (a negative dt counts as 0),
// unless the puzzle is solved. The caller holds it while paused.
tick_screen_clock :: proc(f: ^Screen_Frame, dt: f32, solved: bool) {
	if !solved { f.elapsed += max(dt, 0) }
}
