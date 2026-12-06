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

Logic_Gameplay_State :: struct {
	using frame:     Screen_Frame, // puzzle, clock, tree, cards, buttons, panels
	workspace:       Logic_Workspace, // empty (entry_count 0) when the puzzle can't start
	animation:       Logic_Animation, // the move, undo or restart playing in the formula box

	// Interactive nodes (rebuilt together with the tree after every change).
	tiles:           logic.Tile_List, // tiles of the current formula; index == tile_nodes index
	tile_nodes:      [LOGIC_MAX_TILES]int,
	tile_node_count: int,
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

	load_screen_assets(&state.frame, ctx)
	// Formulas use the UI font (DejaVu Sans): the math fonts lack ∧ ∨ ↔ ⊤ ⊥.
	state.fonts.math = state.fonts.ui
	state.fonts.math_italic = state.fonts.ui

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
			tick_screen_clock(&s.frame, input.dt, logic_workspace_solved(&s.workspace))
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
			position := scale_to_design(&s.frame, input.position)
			if input.wheel != 0 && !s.paused {
				scroll_screen_panels(&s.frame, position, input.wheel, s.workspace.entry_count)
			}
			if node, ok := track_screen_pointer(&s.frame, input, position);
			   ok { lg_activate(s, node) }
		}
	}
	return nil
}

// Rebuilds the tree and node indices from the state: one node per tile,
// left to right inside the formula box without overlapping, one per offered
// move inside the moves panel, and the five buttons. Called on init, resize
// and after every change.
layout_logic_gameplay :: proc(s: ^Logic_Gameplay_State, ctx: ^Context) {
	begin_screen_layout(&s.frame, ctx)
	s.tiles = {}
	s.tile_node_count = 0

	if s.workspace.entry_count > 0 {
		s.tiles = logic.formula_tiles(logic_workspace_current(&s.workspace))
		// The workspace keeps formulas within LOGIC_MAX_TILES; only an authored
		// start could break that, and then the rest is not clickable.
		s.tiles.count = min(s.tiles.count, LOGIC_MAX_TILES)
	}
	for i in 0 ..< s.tiles.count {
		s.tile_nodes[i] = core.ui_add(&s.tree, core.Button{action = int(Screen_Action.Tile)})
		s.tile_node_count += 1
	}
	add_screen_cards(&s.frame, min(s.workspace.moves.count, logic.MAX_MOVES))
	add_screen_buttons(&s.frame)

	ox := s.origin_x
	box := gp_rect_formula_box(ox)
	for i in 0 ..< s.tile_node_count {
		s.tree.nodes[s.tile_nodes[i]].rect = lg_tile_rect(box, s.tile_node_count, i)
	}
	clamp_screen_history(&s.frame, s.workspace.entry_count)
}

// Whether tile `index` is highlighted as part of the selection: its node is
// the selected part or inside it. Nothing is highlighted while the whole
// formula is selected (the scope says so instead).
logic_gameplay_tile_selected :: proc(s: ^Logic_Gameplay_State, index: int) -> bool {
	if index < 0 || index >= s.tiles.count || s.workspace.entry_count == 0 { return false }
	current := logic_workspace_current(&s.workspace)
	if s.workspace.selection == current.root { return false }
	return logic.subtree_has(current, s.workspace.selection, s.tiles.items[index].node)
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
