package logic

import "../engine"

// The LOGIC engine: propositional formulas over single-letter variables, kept
// separate from `algebra` (a different term language, see docs/ROADMAP.md).
//
// Like `algebra`, everything is value-typed with fixed capacities: a Formula is
// a node arena that can be copied, compared and stored in history freely.
//
// Syntax (what parse_formula accepts; format_formula always prints Unicode):
//
//   variable     p q r … (one lowercase letter)
//   constants    ⊤ ⊥                 ASCII: T F
//   not          ¬p                  ASCII: ~p  !p
//   and          p ∧ q               ASCII: p & q
//   or           p ∨ q               ASCII: p | q
//   implies      p → q               ASCII: p -> q
//   iff          p ↔ q               ASCII: p <-> q
//
// Binding, tightest first: ¬, ∧, ∨, →, ↔. ∧ and ∨ group to the left
// (p ∧ q ∧ r = (p ∧ q) ∧ r); → groups to the right (p → q → r = p → (q → r));
// ↔ does not chain: "p ↔ q ↔ r" must be bracketed.

MAX_NODES :: 48
MAX_VARIABLES :: 6 // distinct letters in one formula (a 64-row truth table)
LABEL_CAP :: engine.LABEL_CAP

// ---- Formula tree ----------------------------------------------------------

Formula_Id :: distinct int
NO_FORMULA :: Formula_Id(-1)

Connective :: enum {
	And,
	Or,
	Implies,
	Iff,
}

Var :: struct {
	name: u8, // 'a' ..= 'z'
}

Const :: struct {
	value: bool, // ⊤ / ⊥
}

Not :: struct {
	operand: Formula_Id,
}

Bin :: struct {
	op:          Connective,
	left, right: Formula_Id,
}

Formula_Node :: union {
	Var,
	Const,
	Not,
	Bin,
}

// The zero value (count == 0, root == 0) is "no formula": every procedure
// treats it as empty rather than reading node 0.
Formula :: struct {
	nodes:    [MAX_NODES]Formula_Node,
	count:    int,
	root:     Formula_Id,
	overflow: bool, // the arena was too small while building
}

// The set of variables that are TRUE in one row of a truth table; every other
// variable is false. Also used for "the variables a formula mentions".
Var_Set :: bit_set['a' ..= 'z']

// ---- Errors ----------------------------------------------------------------

Parse_Error :: enum {
	None,
	Empty,
	Unbalanced_Parens,
	Unexpected_Character, // "p # q", "P" (variables are lowercase)
	Expected_Formula, // a connective with an operand missing: "p ∧", "∨ q", "()"
	Chained_Biconditional, // "p ↔ q ↔ r" without brackets
	Too_Many_Nodes,
	Too_Many_Variables, // more than MAX_VARIABLES distinct letters
}

// Why a start / goal pair can't be a puzzle (see validate_puzzle).
Puzzle_Error :: enum {
	None,
	Not_Equivalent, // no sequence of equivalence-preserving rewrites gets there
	Already_Solved, // the start already is the goal
	Empty, // a zero-value start or goal
}

// The outcome of comparing two formulas over every assignment of their
// variables (the union of both formulas' variables).
Equivalence_Check :: struct {
	equivalent:     bool,
	// When not equivalent: one assignment on which they differ (the variables
	// that are true in it). The first such row in truth-table order: variables
	// alphabetically, false before true, the last letter changing fastest.
	counterexample: Var_Set,
}

// ---- Rewrite moves -----------------------------------------------------------
//
// Every law is an equivalence written once as "left ≡ right" (see the Rule
// comments below). A move applies one law at one subformula, Forward (left → right)
// or Backward (right → left). Each law keeps the formula's meaning, so no move
// can break a proof; the puzzle is choosing which ones reach the goal.

MAX_MOVES :: 12 // moves offered at one subformula (9 is the most any shape gets)

Rule :: enum {
	Double_Negation, // ¬¬a ≡ a
	De_Morgan, // ¬(a ∧ b) ≡ ¬a ∨ ¬b      ¬(a ∨ b) ≡ ¬a ∧ ¬b
	Implication, // a → b ≡ ¬a ∨ b
	Contraposition, // a → b ≡ ¬b → ¬a
	Biconditional, // a ↔ b ≡ (a → b) ∧ (b → a)
	Commutation, // a ∧ b ≡ b ∧ a      a ∨ b ≡ b ∨ a      a ↔ b ≡ b ↔ a
	Association, // (a ∧ b) ∧ c ≡ a ∧ (b ∧ c)      (a ∨ b) ∨ c ≡ a ∨ (b ∨ c)
	Distribution, // a ∧ (b ∨ c) ≡ a ∧ b ∨ a ∧ c      a ∨ b ∧ c ≡ (a ∨ b) ∧ (a ∨ c)

	// Simplifying laws (see `simplifies`): Forward only, and the result is
	// always smaller. Their Backward direction would have to invent a part of
	// the formula (which a in "⊤ ≡ a ∨ ¬a"?) or pick a case ("a ≡ a ∧ ⊤" or
	// "a ∨ ⊥"?), and a Move has no room to say which.
	Identity, // a ∧ ⊤ ≡ a      a ∨ ⊥ ≡ a
	Domination, // a ∧ ⊥ ≡ ⊥      a ∨ ⊤ ≡ ⊤
	Complement, // a ∧ ¬a ≡ ⊥      a ∨ ¬a ≡ ⊤
	Idempotence, // a ∧ a ≡ a      a ∨ a ≡ a
	Absorption, // a ∧ (a ∨ b) ≡ a      a ∨ a ∧ b ≡ a
	Constant_Negation, // ¬⊤ ≡ ⊥      ¬⊥ ≡ ⊤
}

Direction :: enum {
	Forward, // the law's left side becomes its right side
	Backward, // the right side becomes the left side
}

Move :: struct {
	rule:      Rule,
	direction: Direction,
	at:        Formula_Id, // the subformula the law rewrites
}

Move_List :: struct {
	items: [MAX_MOVES]Move,
	count: int,
}

Move_Error :: enum {
	None,
	Not_Applicable, // the subformula doesn't have the law's shape, or `at` is not a node
	Too_Many_Nodes, // the result would not fit in MAX_NODES
}

Move_Result :: struct {
	formula: Formula, // identical to the input whenever error != .None
	at:      Formula_Id, // where the rewritten subformula sits in `formula`
	error:   Move_Error,
}

// What the UI shows for a move. Static strings, safe to keep.
Move_View :: struct {
	name: string, // "De Morgan's law"
	law:  string, // the case that applies, as written: "¬(a ∨ b) ≡ ¬a ∧ ¬b"
}
