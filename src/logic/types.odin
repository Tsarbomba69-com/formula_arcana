package logic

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
LABEL_CAP :: 96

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
