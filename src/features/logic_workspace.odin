package features

import "../logic"

// ============================================================================
// Logic_Workspace: the session behind a LOGIC puzzle, the counterpart of
// Workspace for ALGEBRA and ARITHMETIC. Pure (no timers, no UI), value-typed
// and copy-safe; history is an array of formula snapshots.
//
// Something is always selected: the whole formula to begin with, or the part
// the player clicked (through logic.formula_tiles). The moves offered are the
// laws that apply to that part.
// ============================================================================

LOGIC_INITIAL_NOTE :: "Original formula from the codex."

// The most tiles (logic.formula_tiles) a formula may have, so it fits on the
// LOGIC screen's slate. A move whose result would have more is not offered.
LOGIC_MAX_TILES :: 40

Logic_History_Entry :: struct {
	formula: logic.Formula,
	move:    logic.Move, // the move that produced `formula`; unused for entry 0
	title:   string, // the rule's name ("De Morgan's law"); INITIAL_TITLE for entry 0
	note:    string, // the law it used ("¬(a ∧ b) ≡ ¬a ∨ ¬b"); LOGIC_INITIAL_NOTE for entry 0
}

Logic_Workspace :: struct {
	start, goal:   logic.Formula,
	par:           int,
	entries:       [MAX_HISTORY]Logic_History_Entry,
	entry_count:   int,
	selection:     logic.Formula_Id, // a node of the current formula, never NO_FORMULA
	moves:         logic.Move_List, // the moves at `selection`; none once solved
	selected_move: int, // index into `moves`
}

// Starts a puzzle with the whole start formula selected. .Invalid_Start when
// the start or goal does not parse; .Unsolvable when validate_puzzle refuses
// the pair (the goal means something else, or the start already is it).
logic_workspace_init :: proc(puzzle: Puzzle) -> (w: Logic_Workspace, err: Workspace_Error) {
	start, goal, ok := parse_logic_puzzle(puzzle)
	if !ok { return {}, .Invalid_Start }
	if logic.validate_puzzle(start, goal) != .None { return {}, .Unsolvable }
	w.start, w.goal, w.par = start, goal, puzzle.par
	logic_workspace_restart(&w)
	return w, .None
}

logic_workspace_current :: proc(w: ^Logic_Workspace) -> logic.Formula {
	if w.entry_count <= 0 { return {} }
	return w.entries[w.entry_count - 1].formula
}

// Moves applied so far ("STEP 02"); compare with `par`. Never negative.
logic_workspace_step :: proc(w: ^Logic_Workspace) -> int {
	return max(w.entry_count - 1, 0)
}

// Whether the current formula IS the goal (logic.is_solved).
logic_workspace_solved :: proc(w: ^Logic_Workspace) -> bool {
	return w.entry_count > 0 && logic.is_solved(logic_workspace_current(w), w.goal)
}

// Selects the subformula at `node` (a tile's node) and offers its moves.
// Selecting the part that is already selected goes back to the whole formula.
// A node that is not part of the current formula changes nothing.
// The move cursor goes back to the first move.
//
// Moves come in logic.valid_moves order, except that adding ¬¬ (Double
// negation, Backward) comes last: it applies to everything, so first it would
// crowd out the moves that fit the part.
logic_workspace_select :: proc(w: ^Logic_Workspace, node: logic.Formula_Id) {
	current := logic_workspace_current(w)
	if node < 0 || int(node) >= current.count { return }
	w.selection = node == w.selection ? current.root : node
	w.selected_move = 0
	logic_workspace_refresh(w)
}

// false (and no change) when out of range.
logic_workspace_select_move :: proc(w: ^Logic_Workspace, index: int) -> bool {
	if index < 0 || index >= w.moves.count { return false }
	w.selected_move = index
	return true
}

// Moves the cursor through the offered moves, wrapping around (Up / Down).
logic_workspace_step_selection :: proc(w: ^Logic_Workspace, delta: int) {
	if w.moves.count == 0 { return }
	w.selected_move = ((w.selected_move + delta) % w.moves.count + w.moves.count) % w.moves.count
}

// The result of the selected move, without committing it.
logic_workspace_preview :: proc(w: ^Logic_Workspace) -> (result: logic.Formula, ok: bool) {
	if w.selected_move < 0 || w.selected_move >= w.moves.count { return {}, false }
	moved := logic.apply_move(logic_workspace_current(w), w.moves.items[w.selected_move])
	if moved.error != .None { return {}, false }
	return moved.formula, true
}

// Applies the selected move and records it in history. The rewritten part
// stays selected, so the player can keep working on it. false (and no change)
// once solved, when the history is full, or when no move is selected.
logic_workspace_apply :: proc(w: ^Logic_Workspace) -> bool {
	if w.entry_count <= 0 || w.entry_count >= MAX_HISTORY { return false }
	if logic_workspace_solved(w) { return false }
	if w.selected_move < 0 || w.selected_move >= w.moves.count { return false }
	before := logic_workspace_current(w)
	move := w.moves.items[w.selected_move]
	moved := logic.apply_move(before, move)
	if moved.error != .None { return false }
	view := logic.describe_move(before, move)
	w.entries[w.entry_count] = {
		formula = moved.formula,
		move    = move,
		title   = view.name,
		note    = view.law,
	}
	w.entry_count += 1
	w.selection = moved.at
	w.selected_move = 0
	logic_workspace_refresh(w)
	return true
}

// Takes back the last move and selects the whole formula again. false at the
// start formula, which can't be undone.
logic_workspace_undo :: proc(w: ^Logic_Workspace) -> bool {
	if w.entry_count <= 1 { return false } 	// the start formula can't be undone
	w.entry_count -= 1
	w.entries[w.entry_count] = {}
	w.selection = logic_workspace_current(w).root
	w.selected_move = 0
	logic_workspace_refresh(w)
	return true
}

// Back to the start formula, whole formula selected; start, goal and par kept.
logic_workspace_restart :: proc(w: ^Logic_Workspace) {
	for i in 0 ..< MAX_HISTORY { w.entries[i] = {} }
	w.entries[0] = {
		formula = w.start,
		title   = INITIAL_TITLE,
		note    = LOGIC_INITIAL_NOTE,
	}
	w.entry_count = 1
	w.selection = w.start.root
	w.selected_move = 0
	logic_workspace_refresh(w)
}

// The next move of a shortest solution from the current formula (logic.solve,
// up to LOGIC_MAX_MOVES). false once solved, or when the player has wandered
// too far for the solver to find the way back.
logic_workspace_hint :: proc(w: ^Logic_Workspace) -> (move: logic.Move, ok: bool) {
	if logic_workspace_solved(w) { return {}, false }
	s := logic.solve(logic_workspace_current(w), w.goal, LOGIC_MAX_MOVES)
	if s.status != .Solved || s.count == 0 { return {}, false }
	return s.moves[0], true
}

// Shows the hint: selects the part it rewrites and puts the cursor on its
// move, ready to apply. Nothing is applied. false when there is no hint.
logic_workspace_take_hint :: proc(w: ^Logic_Workspace) -> bool {
	hint := logic_workspace_hint(w) or_return
	w.selection = hint.at
	logic_workspace_refresh(w)
	for m, i in w.moves.items[:w.moves.count] {
		if m == hint {
			w.selected_move = i
			return true
		}
	}
	return false
}

// ---- Internals ---------------------------------------------------------------

// The moves at the selection, in logic.valid_moves order with "add ¬¬" moved to
// the end. A solved puzzle offers none, and no move whose result would have
// more than LOGIC_MAX_TILES tiles is offered.
@(private = "file")
logic_workspace_refresh :: proc(w: ^Logic_Workspace) {
	w.moves = {}
	if !logic_workspace_solved(w) {
		current := logic_workspace_current(w)
		all := logic.valid_moves(current, w.selection)
		add_double_negation: Maybe(logic.Move)
		for m in all.items[:all.count] {
			if !logic_workspace_fits(current, m) { continue }
			if m.rule == .Double_Negation && m.direction == .Backward {
				add_double_negation = m
				continue
			}
			w.moves.items[w.moves.count] = m
			w.moves.count += 1
		}
		if m, ok := add_double_negation.?; ok {
			w.moves.items[w.moves.count] = m
			w.moves.count += 1
		}
	}
	if w.selected_move >= w.moves.count { w.selected_move = 0 }
}

// Whether the result of `m` still fits the slate (LOGIC_MAX_TILES tiles).
@(private = "file")
logic_workspace_fits :: proc(current: logic.Formula, m: logic.Move) -> bool {
	moved := logic.apply_move(current, m)
	return moved.error == .None && logic.formula_tiles(moved.formula).count <= LOGIC_MAX_TILES
}
