package features

import "../algebra"

// ============================================================================
// Workspace — the session logic behind the three panels:
// valid moves (left), current formula + preview (center), history (right).
//
// Pure: no timers, no score, no UI. Value-typed and copy-safe; history is an
// array of Equation snapshots, so undo is just "forget the last entry".
//
// Depends only on the equation domain:
//   parse_equation, infer_target, valid_moves, apply_move, describe_move, explain_move, is_solved
// ============================================================================

MAX_HISTORY :: 16 // entry 0 is the initial formula, so at most 15 moves

History_Entry :: struct {
	equation: algebra.Equation,
	title:    algebra.Label, // "Initial formula", "Distribute 3", "Combine constants"
	note:     algebra.Label, // "Original equation from the codex.", "3(x − 4) becomes 3x − 12."
	move:     algebra.Move, // the move that produced `equation`; meaningless for entry 0 (initial formula)
}

Workspace :: struct {
	start, target: algebra.Equation,
	entries:       [MAX_HISTORY]History_Entry,
	entry_count:   int,
	selection:     Maybe(algebra.Expr_Id), // selected term; nil == not a term scope
	selected_op:   int, // selected operator token index; -1 == not an op scope
	moves:         algebra.Move_List, // valid moves for the current scope and filter
	selected_move: int, // index into `moves`
	filter:        Maybe(Category), // nil == every category's moves
	recommended:   Maybe(algebra.Move), // the first move of the unfiltered list; nil when none
	par:           int, // the puzzle's par ("PAR 4"); 0 when unknown
}

Workspace_Error :: enum {
	None,
	Invalid_Start,
	Unsolvable, // the engine cannot infer a single target ("x = value" / "value") from the start
}

INITIAL_TITLE :: "Initial formula"
INITIAL_NOTE :: "Original equation from the codex."

// ---- Construction ----------------------------------------------------------------

// The target is never authored: the engine infers it from the start formula.
// `form` says whether `start` is an equation ("… = …") or an expression ("2 + 3 × 4").
// `par` is kept for display and survives restart.
workspace_init :: proc(
	start: string,
	form := Goal_Form.Equation,
	par := 0,
) -> (
	w: Workspace,
	err: Workspace_Error,
) {
	start_eq, start_err := parse_start(start, form)
	if start_err != .None { return {}, .Invalid_Start }
	target_eq, solvable := algebra.infer_target(start_eq)
	if !solvable { return {}, .Unsolvable }

	w.start = start_eq
	w.target = target_eq
	w.par = par
	workspace_restart(&w)
	return w, .None
}

// ---- Queries ------------------------------------------------------------------------

workspace_current :: proc(w: ^Workspace) -> algebra.Equation {
	if w.entry_count <= 0 { return {} }
	return w.entries[w.entry_count - 1].equation
}

// Number of moves applied == entry_count - 1 ("STEP 02", "2 MOVES"). Never negative.
workspace_step :: proc(w: ^Workspace) -> int {
	return max(w.entry_count - 1, 0)
}

workspace_solved :: proc(w: ^Workspace) -> bool {
	return w.entry_count > 0 && algebra.is_solved(workspace_current(w), w.target)
}

// Result of the selected move without committing it. Never touches history.
workspace_preview :: proc(w: ^Workspace) -> (result: algebra.Equation, ok: bool) {
	if !workspace_has_selected_move(w) { return {}, false }
	return algebra.apply_move(workspace_current(w), w.moves.items[w.selected_move])
}

// A move is "recommended" when it is the first move of the UNFILTERED list,
// so the badge survives narrowing the scope to a single term. Kept by
// workspace_refresh, so asking per card per frame costs nothing.
workspace_is_recommended :: proc(w: ^Workspace, index: int) -> bool {
	if index < 0 || index >= w.moves.count { return false }
	recommended, ok := w.recommended.?
	return ok && w.moves.items[index] == recommended
}

// ---- Selection (preview only) ----------------------------------------------------

// Selecting the already-selected term deselects it. Resets selected_move to 0.
// Tiles that belong to no term (operators, "=") are ignored.
workspace_toggle_term :: proc(w: ^Workspace, term: algebra.Expr_Id) {
	if term == algebra.NO_EXPR { return }
	if current, ok := w.selection.?; ok && current == term {
		w.selection = nil
	} else {
		w.selection = term
		w.selected_op = -1
	}
	w.selected_move = 0
	workspace_refresh(w)
}

// false (and no change) when out of range.
workspace_select_move :: proc(w: ^Workspace, index: int) -> bool {
	if index < 0 || index >= w.moves.count { return false }
	w.selected_move = index
	return true
}

// Wraps around (Up / Down).
workspace_step_selection :: proc(w: ^Workspace, delta: int) {
	count := w.moves.count
	if count == 0 { return }
	w.selected_move = ((w.selected_move + delta) % count + count) % count
}

// Shows only `filter`'s moves (nil: all). Resets selected_move to 0.
workspace_set_filter :: proc(w: ^Workspace, filter: Maybe(Category)) {
	w.filter = filter
	w.selected_move = 0
	workspace_refresh(w)
}

// How many moves of `category` the current scope offers, ignoring the filter.
workspace_category_move_count :: proc(w: ^Workspace, category: Category) -> (count: int) {
	all := workspace_scope_moves(w)
	for m in all.items[:all.count] {
		if move_category(m.kind) == category { count += 1 }
	}
	return
}

// ---- Hints ------------------------------------------------------------------------------

// The next move of a shortest solution from the current formula
// (algebra.solve, up to ALGEBRA_MAX_MOVES) and the first tile, left to right,
// that lists it (algebra.tile_moves). false once solved, or when the solver
// finds no way within the cap.
workspace_hint :: proc(w: ^Workspace) -> (move: algebra.Move, tile: int, ok: bool) {
	if w.entry_count <= 0 || workspace_solved(w) { return {}, -1, false }
	current := workspace_current(w)
	s := algebra.solve(current, w.target, ALGEBRA_MAX_MOVES)
	if s.status != .Solved || s.count == 0 { return {}, -1, false }
	move = s.moves[0]
	tokens := algebra.tokenize(current)
	for i in 0 ..< tokens.count {
		listed := algebra.tile_moves(current, i)
		for m in listed.items[:listed.count] {
			if m == move { return move, i, true }
		}
	}
	return {}, -1, false // the solver only plays tile moves, so never here
}

// Shows the hint: selects its tile (a term's tile as the term selection, an
// operator's as the operator selection), clears a category filter that would
// hide it, and puts the cursor on its move, ready to apply. Nothing is
// applied. false (and no change) when there is no hint.
workspace_take_hint :: proc(w: ^Workspace) -> bool {
	move, tile, ok := workspace_hint(w)
	if !ok { return false }
	token := algebra.tokenize(workspace_current(w)).items[tile]
	if token.term != algebra.NO_EXPR {
		w.selection = token.term
		w.selected_op = -1
	} else {
		w.selection = nil
		w.selected_op = tile
	}
	if filter, filtered := w.filter.?; filtered && move_category(move.kind) != filter {
		w.filter = nil
	}
	workspace_refresh(w)
	for m, i in w.moves.items[:w.moves.count] {
		if m == move {
			w.selected_move = i
			return true
		}
	}
	w.selected_move = 0
	return false
}

// ---- Mutation --------------------------------------------------------------------------

workspace_has_scope :: proc(w: ^Workspace) -> bool {
	return w.selection != nil || w.selected_op >= 0
}

// Selecting the already-selected operator token deselects it and clears any term selection.
workspace_toggle_op :: proc(w: ^Workspace, op_token_idx: int) {
	if op_token_idx < 0 { return }
	if w.selected_op == op_token_idx {
		w.selected_op = -1
	} else {
		w.selected_op = op_token_idx
		w.selection = nil
	}
	w.selected_move = 0
	workspace_refresh(w)
}

// Commits the selected move only when a term is selected. Clears the term selection
// and resets selected_move to 0 because node ids change after a move.
// false when no term or move is selected, the puzzle is solved, or history is full.
workspace_apply :: proc(w: ^Workspace) -> bool {
	if w.entry_count <= 0 || w.entry_count >= MAX_HISTORY { return false }
	if workspace_solved(w) { return false }
	if !workspace_has_scope(w) { return false }
	if !workspace_has_selected_move(w) { return false }

	before := workspace_current(w)
	move := w.moves.items[w.selected_move]
	after, ok := algebra.apply_move(before, move)
	if !ok { return false }

	view := algebra.describe_move(before, move)
	w.entries[w.entry_count] = {
		equation = after,
		title    = view.action,
		note     = algebra.explain_move(before, move),
		move     = move,
	}
	w.entry_count += 1

	w.selection = nil
	w.selected_op = -1
	w.selected_move = 0
	workspace_refresh(w)
	return true
}

workspace_undo :: proc(w: ^Workspace) -> bool {
	if w.entry_count <= 1 { return false } 	// the initial formula cannot be undone

	w.entry_count -= 1
	w.entries[w.entry_count] = {}
	w.selection = nil
	w.selected_op = -1
	w.selected_move = 0
	workspace_refresh(w)
	return true
}

// Back to the initial formula; the start and target are kept.
workspace_restart :: proc(w: ^Workspace) {
	for i in 0 ..< MAX_HISTORY { w.entries[i] = {} }
	w.entries[0].equation = w.start
	algebra.label_set(&w.entries[0].title, INITIAL_TITLE)
	algebra.label_set(&w.entries[0].note, INITIAL_NOTE)
	w.entry_count = 1
	w.selection = nil
	w.selected_op = -1
	w.selected_move = 0
	workspace_refresh(w)
}

// ---- Internals ----------------------------------------------------------------------------

@(private = "file")
workspace_has_selected_move :: proc(w: ^Workspace) -> bool {
	return w.selected_move >= 0 && w.selected_move < w.moves.count
}

// Valid moves for the current formula and scope, before the category filter.
// A solved puzzle never offers moves, whatever the equation domain says.
@(private = "file")
workspace_scope_moves :: proc(w: ^Workspace) -> (moves: algebra.Move_List) {
	if w.entry_count <= 0 || workspace_solved(w) { return }
	if w.selected_op >=
	   0 { return algebra.valid_moves_by_token(workspace_current(w), w.selected_op) }
	return algebra.valid_moves(workspace_current(w), w.selection)
}

// Recomputes the move list for the current formula, scope and filter.
@(private = "file")
workspace_refresh :: proc(w: ^Workspace) {
	w.recommended = nil
	if unfiltered := algebra.valid_moves(workspace_current(w)); unfiltered.count > 0 {
		w.recommended = unfiltered.items[0]
	}
	w.moves = {}
	all := workspace_scope_moves(w)
	filter, filtered := w.filter.?
	for m in all.items[:all.count] {
		if filtered && move_category(m.kind) != filter { continue }
		w.moves.items[w.moves.count] = m
		w.moves.count += 1
	}
	if w.selected_move >= w.moves.count { w.selected_move = 0 }
}
