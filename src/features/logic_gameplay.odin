package features

import "../core"
import "../logic"
import "../shared"
import "core:fmt"
import "core:log"

// ============================================================================
// The LOGIC gameplay screen: Logic_Workspace on screen. Same frame as the
// Transformation screen (header and stats, valid moves on the left, the
// formula and its goal in the middle, history on the right), but the formula
// is boolean logic, the goal is authored, and there is a hint.
//
// Layering follows Gameplay_State: the state OWNS a value-typed UI tree for
// hit testing and focus, rebuilt with the node indices after every change;
// this layer maps events → logic_workspace_* calls → tree.
// ============================================================================

// Labels the screen draws (tests read them back from the renderer).
LOGIC_SOLVED_TEXT :: "EQUIVALENCE PROVEN"
LOGIC_HINT_LABEL :: GP_HINT_LABEL
// The scope line with the whole formula selected. A part shows "SCOPE: " +
// its tiles' text instead ("SCOPE: p ∧ q"), without its own brackets.
LOGIC_SCOPE_WHOLE :: "SCOPE: WHOLE FORMULA"
// Widest the scope text may be, beside the legend, before it shrinks.
LOGIC_SCOPE_MAX_W :: 260

// Button `action` ids used by the LOGIC tree.
Logic_Gameplay_Action :: enum int {
	None,
	Tile,
	Move_Card,
	Apply,
	Undo,
	Restart,
	Hint,
	Pause,
}

Logic_Gameplay_State :: struct {
	puzzle:           Puzzle,
	run:              Run_Info,
	workspace:        Logic_Workspace, // empty (entry_count 0) when the puzzle can't start
	elapsed:          f32, // seconds; frozen while paused or solved
	paused:           bool,
	animation:        Logic_Animation, // the move, undo or restart playing in the formula box
	viewport:         shared.Viewport,
	tree:             core.UI_Tree,
	ix:               core.Interaction,

	// Interactive nodes (rebuilt together with the tree after every change).
	tiles:            logic.Tile_List, // tiles of the current formula; index == tile_nodes index
	tile_nodes:       [LOGIC_MAX_TILES]int,
	tile_node_count:  int,
	move_nodes:       [logic.MAX_MOVES]int, // index == workspace.moves index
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
	background:       shared.Texture_Id,
	measure:          shared.Measure_Text, // kept so updates can rebuild the tree
	design:           shared.Vec2, // window size in design units
	origin_x:         f32, // left margin that centres the 1440-wide content
}

// Opens `puzzle` (a LOGIC puzzle: authored start and goal) with the whole start
// formula selected and the apply button focused. A puzzle that can't start
// (logic_workspace_init refuses it) still opens, with an empty workspace, so
// the player can go back; it logs why.
init_logic_gameplay :: proc(
	ctx: ^Context,
	puzzle: Puzzle,
	run: Run_Info,
) -> (
	state: Logic_Gameplay_State,
) {
	state.puzzle = puzzle
	state.run = run
	workspace, err := logic_workspace_init(puzzle)
	if err == .None {
		state.workspace = workspace
	} else {
		log.warnf("LOGIC puzzle %q cannot start: %v", puzzle.title, err)
	}

	state.fonts.ui = gp_load_font(ctx, GP_FONT_UI_PATH, shared.INVALID_FONT_ID)
	state.fonts.display = gp_load_font(ctx, GP_FONT_DISPLAY_PATH, state.fonts.ui)
	state.fonts.mono = gp_load_font(ctx, GP_FONT_MONO_PATH, state.fonts.ui)
	// Formulas use the UI font (DejaVu Sans): the math fonts lack ∧ ∨ ↔ ⊤ ⊥.
	state.fonts.math = state.fonts.ui
	state.fonts.math_italic = state.fonts.ui
	if ctx.load_texture != nil {
		if texture, ok := ctx.load_texture(GP_BACKGROUND_PATH); ok { state.background = texture }
	}

	layout_logic_gameplay(&state, ctx)
	state.ix.focus = state.apply_node
	return
}

// Events handled (all through the event stream, like the other screens):
//   Key_Input .Up / .Down  → step the move cursor (wraps)        [preview only]
//   Key_Input .Confirm     → apply the selected move
//   Key_Input .Undo        → undo the last move
//   Key_Input .Pause       → toggle pause
//   Key_Input .Back        → Go_Level_Select{difficulty = .Normal}
//   Mouse_Input press + release on the SAME button → that button's action:
//     a tile      → select the part it names (logic_workspace_select)
//     a move card → put the cursor on that move (not applied)
//     APPLY / UNDO LAST / RESTART / HINT (logic_workspace_take_hint) / pause
//   Mouse wheel over the moves panel → scroll its cards; a card scrolled
//     out of the panel can't be clicked
//   Tick_Input{dt}         → advance the clock (unless paused or solved)
// While paused, only Pause, Back and the pause button do anything, and the
// clock and animation hold. Restart also resets the clock. Every change
// rebuilds the tree.
// Animations: apply plays the move forward (logic_move_animation); undo
// rewinds the undone move, captioned with its history title; restart, when
// moves were made, plays logic_restart_animation. A new one replaces the last.
update_logic_gameplay :: proc(s: ^Logic_Gameplay_State, events: []core.Event) -> core.Navigation {
	for event in events {
		#partial switch input in event {
		case shared.Tick_Input:
			if s.paused { continue }
			if !logic_workspace_solved(&s.workspace) { s.elapsed += max(input.dt, 0) }
			logic_animation_tick(&s.animation, input.dt)
		case shared.Key_Input:
			if input.key == .Back { return core.Go_Level_Select{difficulty = .Normal} }
			if input.key == .Pause {
				s.paused = !s.paused
				continue
			}
			if s.paused { continue }
			#partial switch input.key {
			case .Undo: lg_undo(s)
			case .Confirm: lg_apply(s)
			case .Up: lg_step_move(s, -1)
			case .Down: lg_step_move(s, 1)
			}
		case shared.Mouse_Input:
			position := input.position / max(s.viewport.scale, 0.001)
			if input.wheel != 0 && !s.paused { lg_handle_wheel(s, position, input.wheel) }
			lg_handle_buttons(s, input, position)
		}
	}
	return nil
}

// Rebuilds the tree and node indices from the state: one node per tile,
// left to right inside the formula box without overlapping, one per offered
// move inside the moves panel, and the five buttons. Called on init, resize
// and after every change.
layout_logic_gameplay :: proc(s: ^Logic_Gameplay_State, ctx: ^Context) {
	s.viewport = ctx.viewport
	s.design = ctx.viewport.size / max(ctx.viewport.scale, 0.001)
	s.origin_x = max((s.design.x - shared.DESIGN_W) / 2, 0)
	s.measure = ctx.renderer.measure_text
	s.tree = {}
	s.tiles = {}
	s.tile_node_count = 0
	s.move_node_count = 0

	if s.workspace.entry_count > 0 {
		s.tiles = logic.formula_tiles(logic_workspace_current(&s.workspace))
		// The workspace keeps formulas within LOGIC_MAX_TILES; only an authored
		// start could break that, and then the rest is not clickable.
		s.tiles.count = min(s.tiles.count, LOGIC_MAX_TILES)
	}
	for i in 0 ..< s.tiles.count {
		s.tile_nodes[i] = core.ui_add(
			&s.tree,
			core.Button{action = int(Logic_Gameplay_Action.Tile)},
		)
		s.tile_node_count += 1
	}
	for i in 0 ..< min(s.workspace.moves.count, logic.MAX_MOVES) {
		s.move_nodes[i] = core.ui_add(
			&s.tree,
			core.Button{action = int(Logic_Gameplay_Action.Move_Card)},
		)
		s.move_node_count += 1
	}
	s.apply_node = core.ui_add(&s.tree, core.Button{action = int(Logic_Gameplay_Action.Apply)})
	s.undo_node = core.ui_add(&s.tree, core.Button{action = int(Logic_Gameplay_Action.Undo)})
	s.restart_node = core.ui_add(&s.tree, core.Button{action = int(Logic_Gameplay_Action.Restart)})
	s.hint_node = core.ui_add(&s.tree, core.Button{action = int(Logic_Gameplay_Action.Hint)})
	s.pause_node = core.ui_add(&s.tree, core.Button{action = int(Logic_Gameplay_Action.Pause)})

	ox := s.origin_x
	box := gp_rect_formula_box(ox)
	for i in 0 ..< s.tile_node_count {
		s.tree.nodes[s.tile_nodes[i]].rect = lg_tile_rect(box, s.tile_node_count, i)
	}
	for i in 0 ..< s.move_node_count {
		s.tree.nodes[s.move_nodes[i]].rect = gp_move_card_rect(ox, i, s.move_node_count)
	}
	s.moves_scroll_y = clamp(s.moves_scroll_y, 0, lg_moves_scroll_max(s))
	core.ui_scroll_nodes_by(&s.tree, s.move_nodes[:s.move_node_count], s.moves_scroll_y)
	s.history_scroll_y = clamp(s.history_scroll_y, 0, lg_history_scroll_max(s))

	s.tree.nodes[s.apply_node].rect = gp_rect_apply(ox)
	s.tree.nodes[s.undo_node].rect = gp_rect_undo(ox)
	s.tree.nodes[s.restart_node].rect = gp_rect_restart(ox)
	s.tree.nodes[s.hint_node].rect = gp_rect_hint(ox)
	s.tree.nodes[s.pause_node].rect = gp_rect_pause(ox)
}

// Whether tile `index` is highlighted as part of the selection: its node is
// the selected part or inside it. Nothing is highlighted while the whole
// formula is selected (the scope says so instead).
logic_gameplay_tile_selected :: proc(s: ^Logic_Gameplay_State, index: int) -> bool {
	if index < 0 || index >= s.tiles.count || s.workspace.entry_count == 0 { return false }
	current := logic_workspace_current(&s.workspace)
	if s.workspace.selection == current.root { return false }
	return lg_subtree_has(&current, s.workspace.selection, s.tiles.items[index].node, 0)
}

// ---- Actions -------------------------------------------------------------------

LG_TILE_MAX_W :: f32(52)

@(private = "file")
lg_rebuild :: proc(s: ^Logic_Gameplay_State) {
	ctx := Context {
		viewport = s.viewport,
		renderer = {measure_text = s.measure},
	}
	layout_logic_gameplay(s, &ctx)
	if s.tree.count > 0 { s.ix.focus = s.apply_node }
}

@(private = "file")
lg_apply :: proc(s: ^Logic_Gameplay_State) {
	w := &s.workspace
	if w.selected_move < 0 || w.selected_move >= w.moves.count { return }
	before := logic_workspace_current(w)
	move := w.moves.items[w.selected_move]
	if !logic_workspace_apply(w) { return }
	s.animation = {}
	if animation, ok := logic_move_animation(before, logic_workspace_current(w), move); ok {
		s.animation = animation
	}
	s.moves_scroll_y = 0
	s.history_scroll_y = gp_history_content_height(s.workspace.entry_count) // layout clamps it to the end
	lg_rebuild(s)
}

@(private = "file")
// The formula is back at once; the undone move's own animation plays
// backwards over it, so the tiles travel back to where they were.
lg_undo :: proc(s: ^Logic_Gameplay_State) {
	w := &s.workspace
	if w.entry_count <= 1 { return }
	undone := w.entries[w.entry_count - 1]
	before := w.entries[w.entry_count - 2].formula
	if !logic_workspace_undo(w) { return }
	s.animation = {}
	if animation, ok := logic_move_animation(before, undone.formula, undone.move); ok {
		animation.playback = .Rewind
		animation.caption = undone.title
		s.animation = animation
	}
	s.moves_scroll_y = 0
	lg_rebuild(s)
}

@(private = "file")
lg_restart :: proc(s: ^Logic_Gameplay_State) {
	if s.workspace.entry_count == 0 { return } 	// nothing to go back to
	abandoned := logic_workspace_current(&s.workspace)
	had_moves := s.workspace.entry_count > 1
	logic_workspace_restart(&s.workspace)
	s.animation = {}
	if had_moves {
		s.animation = logic_restart_animation(logic_workspace_current(&s.workspace), abandoned)
	}
	s.elapsed = 0
	s.moves_scroll_y = 0
	s.history_scroll_y = 0
	lg_rebuild(s)
}

@(private = "file")
lg_hint :: proc(s: ^Logic_Gameplay_State) {
	if !logic_workspace_take_hint(&s.workspace) { return }
	lg_reveal_selected_move(s)
	lg_rebuild(s)
}

@(private = "file")
lg_step_move :: proc(s: ^Logic_Gameplay_State, delta: int) {
	logic_workspace_step_selection(&s.workspace, delta)
	lg_reveal_selected_move(s)
	lg_rebuild(s)
}

// Scrolls the moves panel so the card under the cursor is in view.
@(private = "file")
lg_reveal_selected_move :: proc(s: ^Logic_Gameplay_State) {
	gp_reveal_card(
		&s.moves_scroll_y,
		s.origin_x,
		s.workspace.selected_move,
		s.workspace.moves.count,
	)
}

// ---- Input ---------------------------------------------------------------------

@(private = "file")
lg_handle_wheel :: proc(s: ^Logic_Gameplay_State, position: shared.Vec2, wheel: f32) {
	if shared.contains_point(gp_moves_view_rect(s.origin_x), position) {
		previous := s.moves_scroll_y
		s.moves_scroll_y = clamp(
			s.moves_scroll_y - wheel * GP_SCROLL_STEP,
			0,
			lg_moves_scroll_max(s),
		)
		core.ui_scroll_nodes_by(
			&s.tree,
			s.move_nodes[:s.move_node_count],
			s.moves_scroll_y - previous,
		)
	} else if shared.contains_point(gp_history_view_rect(s.origin_x), position) {
		s.history_scroll_y = clamp(
			s.history_scroll_y - wheel * GP_SCROLL_STEP,
			0,
			lg_history_scroll_max(s),
		)
	}
}

// Hover / press / release; a press and release on the same button activates
// it. Move cards scrolled out of their panel are not hit.
@(private = "file")
lg_handle_buttons :: proc(
	s: ^Logic_Gameplay_State,
	input: shared.Mouse_Input,
	position: shared.Vec2,
) {
	hit, over := core.ui_button_at(&s.tree, position)
	if over &&
	   lg_is_move_node(s, hit) &&
	   !shared.contains_point(gp_moves_view_rect(s.origin_x), position) {
		over = false
	}
	if over { s.ix.hover = hit } else { s.ix.hover = nil }
	if input.pressed && over { s.ix.pressed = hit; s.ix.focus = hit }
	if input.released {
		if pressed, ok := s.ix.pressed.?; ok {
			s.ix.pressed = nil
			if over && hit == pressed { lg_activate(s, hit) }
		}
	}
}

@(private = "file")
lg_is_move_node :: proc(s: ^Logic_Gameplay_State, node: int) -> bool {
	for move_node in s.move_nodes[:s.move_node_count] {
		if move_node == node { return true }
	}
	return false
}

@(private = "file")
lg_activate :: proc(s: ^Logic_Gameplay_State, node: int) {
	if s.paused {
		if node == s.pause_node { s.paused = false }
		return
	}
	for i in 0 ..< s.tile_node_count {
		if node == s.tile_nodes[i] {
			logic_workspace_select(&s.workspace, s.tiles.items[i].node)
			s.moves_scroll_y = 0
			lg_rebuild(s)
			return
		}
	}
	for i in 0 ..< s.move_node_count {
		if node == s.move_nodes[i] {
			_ = logic_workspace_select_move(&s.workspace, i)
			return
		}
	}
	switch node {
	case s.apply_node: lg_apply(s)
	case s.undo_node: lg_undo(s)
	case s.restart_node: lg_restart(s)
	case s.hint_node: lg_hint(s)
	case s.pause_node: s.paused = true
	}
}

// ---- Geometry ------------------------------------------------------------------

// Tiles share one width (never wider than LG_TILE_MAX_W), centred in the box.
lg_tile_rect :: proc(box: shared.Rect, count, index: int) -> shared.Rect {
	w := min(gp_formula_tile_width(box, count), LG_TILE_MAX_W)
	total := f32(count) * w + f32(max(count - 1, 0)) * GP_TILE_GAP
	x := box.x + (box.w - total) / 2 + f32(index) * (w + GP_TILE_GAP)
	return {x, box.y + GP_TILE_TOP_INSET, w, GP_TILE_H}
}

lg_moves_scroll_max :: proc(s: ^Logic_Gameplay_State) -> f32 {
	return max(gp_moves_content_height(s.move_node_count) - gp_moves_view_rect(s.origin_x).h, 0)
}

lg_history_scroll_max :: proc(s: ^Logic_Gameplay_State) -> f32 {
	return max(
		gp_history_content_height(s.workspace.entry_count) - gp_history_view_rect(s.origin_x).h,
		0,
	)
}

// Whether `node` is `at` or inside it.
@(private = "file")
lg_subtree_has :: proc(f: ^logic.Formula, at, node: logic.Formula_Id, depth: int) -> bool {
	if at == node { return true }
	if at < 0 || int(at) >= f.count || depth > logic.MAX_NODES { return false }
	#partial switch n in f.nodes[at] {
	case logic.Not: return lg_subtree_has(f, n.operand, node, depth + 1)
	case logic.Bin:
		return(
				lg_subtree_has(f, n.left, node, depth + 1) ||
				lg_subtree_has(f, n.right, node, depth + 1) \
			)
	}
	return false
}

// Whether the selection is the whole formula (always, before a start loads).
lg_whole_selected :: proc(s: ^Logic_Gameplay_State) -> bool {
	return(
		s.workspace.entry_count == 0 ||
		s.workspace.selection == logic_workspace_current(&s.workspace).root \
	)
}

// The scope line: the selected part (logic.part_span), or the whole formula.
// The result aliases `buf`.
lg_scope_text :: proc(s: ^Logic_Gameplay_State, buf: []u8) -> string {
	if lg_whole_selected(s) { return LOGIC_SCOPE_WHOLE }
	span, ok := logic.part_span(
		logic_workspace_current(&s.workspace),
		s.tiles,
		s.workspace.selection,
	)
	if !ok { return LOGIC_SCOPE_WHOLE }
	part: [logic.SCOPE_TEXT_CAP]u8
	return fmt.bprintf(buf, "SCOPE: %s", logic.format_tiles(s.tiles, span[0], span[1], part[:]))
}
