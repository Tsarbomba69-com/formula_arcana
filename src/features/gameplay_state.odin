package features

import "../algebra"
import "../core"
import "../shared"
import "core:fmt"
import "core:log"

// ============================================================================
// The "Transformation" gameplay screen: screen state, input, and the
// apply / undo / restart actions.
//
// Shape follows Level_Select_State: the state OWNS a value-typed UI tree and
// the node indices that tests/handlers need. The puzzle session (history,
// selection, valid moves) lives in workspace.odin; this layer maps events →
// workspace calls → tree. Puzzle data is in puzzles.odin, move animations in
// gameplay_animation.odin (prepare) and gameplay_animation_view.odin (draw).
// ============================================================================

// Button `action` ids used by the gameplay tree.
Gameplay_Action :: enum int {
	None,
	Move_Card, // + card index in the node lookup
	Term_Tile,
	Apply,
	Undo,
	Restart,
	Pause,
	Category_Tab,
	Hint,
}

GP_HINT_LABEL :: "HINT"
// The scope line with nothing selected, or with "=" selected (it anchors Swap
// sides, a move on the whole equation). A selected term or operator shows
// "SCOPE: " + its tiles' text instead ("SCOPE: −4", "SCOPE: 3(x − 4) + 8").
GP_SCOPE_WHOLE_EQUATION :: "SCOPE: WHOLE EQUATION"
GP_SCOPE_WHOLE_EXPRESSION :: "SCOPE: WHOLE EXPRESSION"
// Widest the scope text may be, beside the legend, before it shrinks.
GP_SCOPE_MAX_W :: 240

Gameplay_Fonts :: struct {
	ui, display, mono, math, math_italic: shared.Font_Id,
}

Gameplay_Scroll_Drag :: enum {
	None,
	Moves,
	History,
}

Gameplay_Selection_Kind :: enum {
	None,
	Term,
	Operator,
}

Gameplay_Selection :: struct {
	kind:        Gameplay_Selection_Kind,
	token_index: int, // tile index for operator or term selection
	term:        algebra.Expr_Id,
}

Gameplay_State :: struct {
	puzzle:            Puzzle,
	run:               Run_Info,
	workspace:         Workspace,
	elapsed:           f32, // seconds; frozen while paused or solved
	paused:            bool,
	viewport:          shared.Viewport,
	tree:              core.UI_Tree,
	ix:                core.Interaction,
	font:              shared.Font_Id,

	// Interactive nodes (rebuilt together with the tree after every state change).
	move_nodes:        [algebra.MAX_MOVES]int,
	move_node_count:   int,
	moves_scroll_y:    f32,
	history_scroll_y:  f32,
	scroll_drag:       Gameplay_Scroll_Drag,
	scroll_drag_y:     f32,
	scroll_drag_start: f32,
	tile_nodes:        [algebra.MAX_TOKENS]int, // index == token index
	tile_node_count:   int,
	selection:         Gameplay_Selection,
	formula_animation: Gameplay_Animation,
	apply_node:        int,
	undo_node:         int,
	restart_node:      int,
	pause_node:        int,
	hint_node:         int, // HINT: workspace_take_hint (goal panel, gp_rect_hint)
	tab_nodes:         [Category]int, // category tabs: filter the valid moves

	// Visuals (owned by gameplay_view.odin)
	fonts:             Gameplay_Fonts,
	background:        shared.Texture_Id,
	measure:           shared.Measure_Text, // kept so update_gameplay can call gameplay_rebuild
	design:            shared.Vec2, // window size in design units
	origin_x:          f32, // left margin that centres the 1440-wide content
	tokens:            algebra.Token_List, // tiles of the current formula (index == tile_nodes index)
	tile_font_size:    f32,
}

GP_FONT_UI_PATH: cstring = "assets/fonts/DejaVuSans.ttf"
GP_FONT_DISPLAY_PATH: cstring = "assets/fonts/Cinzel-SemiBold.ttf"
GP_FONT_MONO_PATH: cstring = "assets/fonts/JetBrainsMono-Regular.ttf"
GP_FONT_MATH_PATH: cstring = "assets/fonts/STIXTwoText-Regular.ttf"
GP_FONT_MATH_ITALIC_PATH: cstring = "assets/fonts/STIXTwoText-Italic.ttf"
GP_BACKGROUND_PATH: cstring = "assets/images/main_menu_bg.png"

init_gameplay :: proc(ctx: ^Context, puzzle: Puzzle, run: Run_Info) -> (state: Gameplay_State) {
	state.puzzle = puzzle
	state.run = run

	workspace, err := workspace_init(
		puzzle.start,
		CATEGORIES[puzzle.category].goal_form,
		puzzle.par,
	)
	if err == .None {
		state.workspace = workspace
	} else {
		log.errorf("Puzzle %q cannot start: %v", puzzle.title, err)
	}

	state.fonts.ui = gp_load_font(ctx, GP_FONT_UI_PATH, shared.INVALID_FONT_ID)
	state.fonts.display = gp_load_font(ctx, GP_FONT_DISPLAY_PATH, state.fonts.ui)
	state.fonts.mono = gp_load_font(ctx, GP_FONT_MONO_PATH, state.fonts.ui)
	state.fonts.math = gp_load_font(ctx, GP_FONT_MATH_PATH, state.fonts.ui)
	state.fonts.math_italic = gp_load_font(ctx, GP_FONT_MATH_ITALIC_PATH, state.fonts.math)
	if ctx.load_texture != nil {
		if texture, ok := ctx.load_texture(GP_BACKGROUND_PATH); ok { state.background = texture }
	}

	layout_gameplay(&state, ctx)
	state.ix.focus = state.apply_node
	return
}

// Events handled (all through the event stream, like the other screens):
//   Key_Input .Up/.Down   → step selected move (wraps)         [preview only]
//   Key_Input .Confirm    → apply selected move
//   Key_Input .Undo       → undo last move
//   Key_Input .Pause      → toggle pause
//   Key_Input .Back       → Go_Level_Select{difficulty = .Normal}
//   Mouse_Input press+release on the SAME button → that button's action
//   Tick_Input{dt}        → advance the clock (unless paused / solved)
update_gameplay :: proc(s: ^Gameplay_State, events: []core.Event) -> core.Navigation {
	for event in events {
		#partial switch input in event {
		case shared.Tick_Input: if !s.paused { gameplay_tick(s, max(input.dt, 0)) }
		case shared.Key_Input: switch input.key {
				case .Back: return core.Go_Level_Select{difficulty = .Normal}
				case .Pause: s.paused = !s.paused
				case .Undo: if !s.paused { _ = gameplay_undo(s) }
				case .Up:
					workspace_step_selection(&s.workspace, -1)
					gameplay_rebuild(s)
				case .Down:
					workspace_step_selection(&s.workspace, 1)
					gameplay_rebuild(s)
				case .Confirm: if !s.paused { _ = gameplay_apply_selected(s) }
				case .Left, .Right:
				}
		case shared.Mouse_Input:
			position := input.position / max(s.viewport.scale, 0.001)
			if input.wheel != 0 { gp_handle_wheel(s, position, input.wheel) }
			if gp_handle_scrollbar(s, input, position) {
				s.ix.hover = nil
				s.ix.pressed = nil
				continue
			}
			if nav := gp_handle_buttons(s, input, position); nav != nil { return nav }
		}
	}
	return nil
}

// Advances the puzzle clock (frozen once solved) and the formula animation.
gameplay_tick :: proc(s: ^Gameplay_State, dt: f32) {
	if !workspace_solved(&s.workspace) { s.elapsed += dt }
	if s.formula_animation.duration > 0 {
		s.formula_animation.elapsed += dt * gameplay_playback_rate(s.formula_animation.playback)
		if s.formula_animation.elapsed >= s.formula_animation.duration {
			s.formula_animation = {}
		}
	}
}

// Scrolls whichever panel (moves or history) is under the cursor.
gp_handle_wheel :: proc(s: ^Gameplay_State, position: shared.Vec2, wheel: f32) {
	if shared.contains_point(gp_moves_view_rect(s.origin_x), position) {
		previous_scroll := s.moves_scroll_y
		s.moves_scroll_y = clamp(
			s.moves_scroll_y - wheel * GP_SCROLL_STEP,
			0,
			gp_moves_scroll_max(s),
		)
		delta := s.moves_scroll_y - previous_scroll
		core.ui_scroll_nodes_by(&s.tree, s.move_nodes[:s.move_node_count], delta)
	} else if shared.contains_point(gp_history_view_rect(s.origin_x), position) {
		s.history_scroll_y = clamp(
			s.history_scroll_y - wheel * GP_SCROLL_STEP,
			0,
			gp_history_scroll_max(s),
		)
	}
}

// Starts, continues, or ends a scrollbar drag. True when the scrollbar owns
// this mouse event, so buttons underneath must ignore it.
gp_handle_scrollbar :: proc(
	s: ^Gameplay_State,
	input: shared.Mouse_Input,
	position: shared.Vec2,
) -> (
	consumed: bool,
) {
	if input.pressed {
		consumed = gp_begin_scrollbar_drag(s, position)
	}
	if s.scroll_drag != .None && input.down {
		gp_update_scrollbar_drag(s, position.y)
		consumed = true
	}
	if input.released && s.scroll_drag != .None {
		s.scroll_drag = .None
		consumed = true
	}
	return
}

// Hover / press / release on UI buttons; a press and release on the same
// button activates it. Move cards scrolled out of their panel are not hit.
gp_handle_buttons :: proc(
	s: ^Gameplay_State,
	input: shared.Mouse_Input,
	position: shared.Vec2,
) -> core.Navigation {
	hit, over := core.ui_button_at(&s.tree, position)
	if over &&
	   gp_is_move_node(s, hit) &&
	   !shared.contains_point(gp_moves_view_rect(s.origin_x), position) {
		over = false
	}
	if over { s.ix.hover = hit } else { s.ix.hover = nil }
	if input.pressed && over { s.ix.pressed = hit; s.ix.focus = hit }
	if input.released {
		if pressed, ok := s.ix.pressed.?; ok {
			s.ix.pressed = nil
			if over && hit == pressed { return gameplay_activate(s, hit) }
		}
	}
	return nil
}

gameplay_rebuild :: proc(s: ^Gameplay_State) {
	ctx := Context {
		viewport = s.viewport,
		renderer = {measure_text = s.measure},
	}
	layout_gameplay(s, &ctx)
	if s.tree.count > 0 { s.ix.focus = s.apply_node }
}

// Activates a button; a category tab may ask to leave for another puzzle.
gameplay_activate :: proc(s: ^Gameplay_State, node: int) -> core.Navigation {
	if s.paused {
		if node == s.pause_node { s.paused = false }
		return nil
	}
	for category in Category {
		if node == s.tab_nodes[category] {
			gameplay_toggle_filter(s, category)
			return nil
		}
	}
	for i in 0 ..< s.move_node_count {
		if node == s.move_nodes[i] {
			_ = workspace_select_move(&s.workspace, i)
			return nil
		}
	}
	for i in 0 ..< s.tile_node_count {
		if node == s.tile_nodes[i] {
			token := s.tokens.items[i]
			if token.term != algebra.NO_EXPR {
				workspace_toggle_term(&s.workspace, token.term)
				gameplay_rebuild(s)
			} else if token.kind == .Operator {
				workspace_toggle_op(&s.workspace, i)
				gameplay_rebuild(s)
			}
			return nil
		}
	}
	switch node {
	case s.apply_node: _ = gameplay_apply_selected(s)
	case s.undo_node: _ = gameplay_undo(s)
	case s.restart_node: gameplay_restart(s)
	case s.hint_node: gameplay_hint(s)
	case s.pause_node: s.paused = true
	}
	return nil
}

// HINT: shows the next move of a shortest solution (workspace_take_hint),
// scrolling its card into view. Nothing is applied. Ignored while paused or
// once solved.
gameplay_hint :: proc(s: ^Gameplay_State) {
	if s.paused || workspace_solved(&s.workspace) { return }
	if !workspace_take_hint(&s.workspace) { return }
	gp_reveal_card(
		&s.moves_scroll_y,
		s.origin_x,
		s.workspace.selected_move,
		s.workspace.moves.count,
	)
	gameplay_rebuild(s)
}

// A tab narrows the valid moves to its category; clicking the active tab again
// shows every category's moves. A tab with no moves can still be selected.
gameplay_toggle_filter :: proc(s: ^Gameplay_State, category: Category) {
	if current, ok := s.workspace.filter.?; ok && current == category {
		workspace_set_filter(&s.workspace, nil)
	} else {
		workspace_set_filter(&s.workspace, category)
	}
	s.moves_scroll_y = 0
	gameplay_rebuild(s)
}

// Back to the puzzle's first formula with a fresh clock. When there was progress
// to throw away, the abandoned formula melts back into the start formula.
gameplay_restart :: proc(s: ^Gameplay_State) {
	w := &s.workspace
	abandoned := workspace_current(w)
	had_moves := w.entry_count > 1
	s.formula_animation = {}
	workspace_restart(w)
	s.elapsed = 0
	if had_moves {
		s.formula_animation = gameplay_restart_animation(workspace_current(w), abandoned)
	}
	gameplay_rebuild(s)
}

gameplay_apply_selected :: proc(s: ^Gameplay_State) -> bool {
	if s.workspace.selected_move < 0 ||
	   s.workspace.selected_move >= s.workspace.moves.count { return false }
	before := workspace_current(&s.workspace)
	move := s.workspace.moves.items[s.workspace.selected_move]
	s.formula_animation = {}
	if !workspace_apply(&s.workspace) { return false }
	if animation, ok := gameplay_move_animation(before, workspace_current(&s.workspace), move);
	   ok {
		s.formula_animation = animation
	}
	s.history_scroll_y = gp_history_scroll_max(s)
	gameplay_rebuild(s)
	return true
}

// Undo pops the last step and rewinds that step's own animation: the formula is
// already back to the earlier step while the tiles travel back to it.
// A rewind already playing is replaced, so repeated presses stay responsive.
gameplay_undo :: proc(s: ^Gameplay_State) -> bool {
	w := &s.workspace
	if w.entry_count <= 1 { return false }
	undone := w.entries[w.entry_count - 1]
	before := w.entries[w.entry_count - 2].equation
	s.formula_animation = {}
	if !workspace_undo(w) { return false }
	if animation, ok := gameplay_move_animation(before, undone.equation, undone.move); ok {
		animation.playback = .Rewind
		animation.caption = undone.title
		s.formula_animation = animation
	}
	gameplay_rebuild(s)
	return true
}

gp_load_font :: proc(ctx: ^Context, path: cstring, fallback: shared.Font_Id) -> shared.Font_Id {
	if ctx.load_font == nil { return fallback }
	id, ok := ctx.load_font(path, 64)
	if ok && id != shared.INVALID_FONT_ID { return id }
	log.infof("Font %s unavailable, using fallback", path)
	return fallback
}

// The scope line: the selected term with its sign (algebra.term_span), the
// operation a selected operator joins (algebra.operation_span), or the whole
// equation or expression. The result aliases `buf`.
gp_scope_text :: proc(s: ^Gameplay_State, buf: []u8) -> string {
	span: [2]int
	ok: bool
	switch s.selection.kind {
	case .Term: span, ok = algebra.term_span(s.tokens, s.selection.term)
	case .Operator: span, ok = algebra.operation_span(s.tokens, s.selection.token_index)
	case .None:
	}
	if !ok {
		is_expr := algebra.is_expression(workspace_current(&s.workspace))
		return is_expr ? GP_SCOPE_WHOLE_EXPRESSION : GP_SCOPE_WHOLE_EQUATION
	}
	part: [algebra.SCOPE_TEXT_CAP]u8
	return fmt.bprintf(
		buf,
		"SCOPE: %s",
		algebra.format_tokens(s.tokens, span[0], span[1], part[:]),
	)
}
