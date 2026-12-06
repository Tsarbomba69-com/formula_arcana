package algebra

import "core:mem"
import "core:strings"

// Finds a shortest sequence of moves that takes a puzzle start to its target.
// It works out par, drives hints, and checks that every shipped puzzle can be
// finished: the search runs over exactly the moves a player can make
// (player_moves), not only the ones the recommender suggests, so par is never
// beaten.
//
// Like the LOGIC solver, a search is bounded twice: by `max_moves` and by
// MAX_SEARCH_STATES distinct equations.

MAX_SOLUTION_MOVES :: 16
MAX_SEARCH_STATES :: 50_000 // distinct equations one search may visit

// Empty comes first, so a zero-value Solver_Result never reads as Solved.
Solver_Status :: enum {
	Empty, // a zero-value or overflowed start or target
	Solved, // `moves` take start to the target (none when it already is solved)
	No_Solution, // every sequence of up to max_moves moves was tried
	Search_Limit, // gave up after MAX_SEARCH_STATES equations: unknown
}

Solver_Result :: struct {
	status: Solver_Status,
	// When Solved: applied in order with apply_move, each to the equation the
	// previous one produced (so each `target` is a node of that equation),
	// they take start to an equation is_solved accepts for the target. Every
	// one is in player_moves of the equation it applies to.
	moves:  [MAX_SOLUTION_MOVES]Move,
	count:  int,
	states: int, // distinct equations visited, for tuning search limits
}

// A shortest solution: no sequence of fewer player moves reaches the target.
// Among several shortest ones, the same one is returned every time.
// `max_moves` is clamped to [0, MAX_SOLUTION_MOVES]. Works for expressions
// too (an ARITHMETIC start and its number target). Scratch memory comes from
// `allocator` and is freed before returning.
solve :: proc(
	start, target: Equation,
	max_moves: int,
	allocator := context.allocator,
) -> Solver_Result {
	if start.count == 0 || start.overflow || target.count == 0 || target.overflow {
		return {status = .Empty}
	}
	if is_solved(start, target) { return {status = .Solved, states = 1} }
	depth_limit := clamp(max_moves, 0, MAX_SOLUTION_MOVES)

	// Breadth-first, one layer of moves at a time. Every equation visited is
	// remembered by its text (format_equation is one-to-one on what the
	// player sees); only the current layer keeps whole equations, the ones
	// apply_move built, so the moves recorded replay exactly from `start`.
	strings_arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&strings_arena, allocator, allocator)
	defer mem.dynamic_arena_destroy(&strings_arena)
	text_allocator := mem.dynamic_arena_allocator(&strings_arena)
	states := make([dynamic]Search_State, allocator)
	defer delete(states)
	seen := make(map[string]struct{}, allocator)
	defer delete(seen)
	layer := make([dynamic]Layer_Item, allocator)
	defer delete(layer)
	next := make([dynamic]Layer_Item, allocator)
	defer delete(next)

	buf: [SEARCH_TEXT_CAP]u8
	seen[strings.clone(format_equation(start, buf[:]), text_allocator)] = {}
	append(&states, Search_State{parent = -1})
	append(&layer, Layer_Item{eq = start, state = 0})

	// Each state's moves and their results, worked out together.
	results := make([]Equation, MAX_PLAYER_MOVES, allocator)
	defer delete(results, allocator)

	for depth in 0 ..< depth_limit {
		clear(&next)
		for &item in layer {
			moves := alg_player_moves(item.eq, results)
			for m, i in moves.items[:moves.count] {
				after := results[i]
				text := format_equation(after, buf[:])
				if text in seen { continue }
				if len(states) >= MAX_SEARCH_STATES {
					return {status = .Search_Limit, states = len(states)}
				}
				seen[strings.clone(text, text_allocator)] = {}
				append(&states, Search_State{parent = item.state, move = m, depth = depth + 1})
				if is_solved(after, target) { return solution_to(states[:], len(states) - 1) }
				append(&next, Layer_Item{eq = after, state = len(states) - 1})
			}
		}
		if len(next) == 0 { break }
		layer, next = next, layer
	}
	return {status = .No_Solution, states = len(states)}
}

// Room for any equation's text: MAX_TOKENS tokens of a few bytes each, with
// fractions, signs and spaces; generous, so two equations never collide.
@(private = "file")
SEARCH_TEXT_CAP :: 1024

@(private = "file")
Search_State :: struct {
	parent: int, // the state it was reached from; -1 for the start
	move:   Move, // the move from the parent, naming the parent's nodes
	depth:  int, // moves from the start
}

@(private = "file")
Layer_Item :: struct {
	eq:    Equation,
	state: int, // index into the search's states
}

// The moves along the chain from the start to `goal_index`, in order.
@(private = "file")
solution_to :: proc(states: []Search_State, goal_index: int) -> (s: Solver_Result) {
	s.status = .Solved
	s.states = len(states)
	s.count = states[goal_index].depth
	k := s.count
	for i := goal_index; states[i].parent >= 0; i = states[i].parent {
		k -= 1
		s.moves[k] = states[i].move
	}
	return
}

// The target state of a puzzle start, inferred exactly:
//   equation   → "x = value": both sides reduced to a·x + b (brackets expanded) and solved.
//   expression → "value": the single number it evaluates to.
// ok == false when the engine does not understand a term, an equation has no
// variable or no unique solution (0x = c), an expression has a variable, or the
// arithmetic overflows.
infer_target :: proc(start: Equation) -> (target: Equation, ok: bool) {
	eq := start
	if eq.count == 0 || eq.overflow { return }
	name: u8
	coef, constant: [2]Rational
	for side in Side {
		info := alg_analyze(&eq, side)
		if !info.ok { return }
		coef[side], constant[side] = whole_rational(0), whole_rational(0)
		specs: Spec_List
		for t in info.items[:info.count] {
			switch t.kind {
			case .Const: spec_push(&specs, Spec{kind = .Const, value = t.value})
			case .Var: spec_push(&specs, Spec{kind = .Var, value = t.value, name = t.name})
			case .Group:
				expanded := alg_expand_group(&eq, t) or_return
				for e in expanded.items[:expanded.count] { spec_push(&specs, e) }
			case .Other: return
			}
		}
		for s in specs.items[:specs.count] {
			if s.kind == .Var {
				if name != 0 && name != s.name { return }
				name = s.name
			}
		}
		coef[side] = alg_sum_specs(specs, .Var) or_return
		constant[side] = alg_sum_specs(specs, .Const) or_return
	}
	if start.rhs == NO_EXPR {
		if name != 0 { return } 	// expressions are pure arithmetic
		value := [1]Spec{{kind = .Const, value = constant[Side.Left]}}
		return alg_assemble(&eq, value[:], nil)
	}
	if name == 0 { return }

	// a_l·x + b_l = a_r·x + b_r  →  x = (b_r − b_l) / (a_l − a_r)
	a := subtract_rational(coef[Side.Left], coef[Side.Right]) or_return
	if rational_is_zero(a) { return }
	b := subtract_rational(constant[Side.Right], constant[Side.Left]) or_return
	value := divide_rational(b, a) or_return

	left := [1]Spec{{kind = .Var, value = whole_rational(1), name = name}}
	right := [1]Spec{{kind = .Const, value = value}}
	return alg_assemble(&eq, left[:], right[:])
}
