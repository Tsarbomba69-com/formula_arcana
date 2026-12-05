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
logic_workspace_init :: proc(puzzle: Logic_Puzzle) -> (w: Logic_Workspace, err: Workspace_Error) {
	// TODO(logic chunk 10)
	return
}

logic_workspace_current :: proc(w: ^Logic_Workspace) -> logic.Formula {
	// TODO(logic chunk 10)
	return {}
}

// Moves applied so far ("STEP 02"); compare with `par`. Never negative.
logic_workspace_step :: proc(w: ^Logic_Workspace) -> int {
	// TODO(logic chunk 10)
	return 0
}

// Whether the current formula IS the goal (logic.is_solved).
logic_workspace_solved :: proc(w: ^Logic_Workspace) -> bool {
	// TODO(logic chunk 10)
	return false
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
	// TODO(logic chunk 10)
}

// false (and no change) when out of range.
logic_workspace_select_move :: proc(w: ^Logic_Workspace, index: int) -> bool {
	// TODO(logic chunk 10)
	return false
}

// Moves the cursor through the offered moves, wrapping around (Up / Down).
logic_workspace_step_selection :: proc(w: ^Logic_Workspace, delta: int) {
	// TODO(logic chunk 10)
}

// The result of the selected move, without committing it.
logic_workspace_preview :: proc(w: ^Logic_Workspace) -> (result: logic.Formula, ok: bool) {
	// TODO(logic chunk 10)
	return
}

// Applies the selected move and records it in history. The rewritten part
// stays selected, so the player can keep working on it. false (and no change)
// once solved, when the history is full, or when no move is selected.
logic_workspace_apply :: proc(w: ^Logic_Workspace) -> bool {
	// TODO(logic chunk 10)
	return false
}

// Takes back the last move and selects the whole formula again. false at the
// start formula, which can't be undone.
logic_workspace_undo :: proc(w: ^Logic_Workspace) -> bool {
	// TODO(logic chunk 10)
	return false
}

// Back to the start formula, whole formula selected; start, goal and par kept.
logic_workspace_restart :: proc(w: ^Logic_Workspace) {
	// TODO(logic chunk 10)
}

// The next move of a shortest solution from the current formula (logic.solve,
// up to LOGIC_MAX_MOVES). false once solved, or when the player has wandered
// too far for the solver to find the way back.
logic_workspace_hint :: proc(w: ^Logic_Workspace) -> (move: logic.Move, ok: bool) {
	// TODO(logic chunk 10)
	return
}

// Shows the hint: selects the part it rewrites and puts the cursor on its
// move, ready to apply. Nothing is applied. false when there is no hint.
logic_workspace_take_hint :: proc(w: ^Logic_Workspace) -> bool {
	// TODO(logic chunk 10)
	return false
}
