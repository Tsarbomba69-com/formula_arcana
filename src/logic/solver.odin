package logic

import "core:mem"
import "core:strings"

// Finds a shortest sequence of moves that rewrites one formula into another.
// It checks that LOGIC puzzles can be completed (an equivalent goal is not
// always reachable: the simplifying laws only run Forward) and works out each
// puzzle's par. Later it can drive hints.
//
// The search space grows about five-fold with each move (every subformula can
// always gain ¬¬), so a search is bounded twice: by `max_moves` and by
// MAX_SEARCH_STATES distinct formulas. A typical 6-move puzzle visits a few
// thousand; proving there is no solution within 8 moves can take ~400,000.

MAX_SOLUTION_MOVES :: 16
MAX_SEARCH_STATES :: 100_000 // distinct formulas one search may visit

// Empty comes first, so a zero-value Solution never reads as Solved.
Solve_Status :: enum {
	Empty, // a zero-value start or goal
	Solved, // `moves` rewrites start into goal (none when they are the same)
	Not_Equivalent, // no sequence of moves can exist: the meanings differ
	No_Solution, // every sequence of up to max_moves moves was tried
	Search_Limit, // gave up after MAX_SEARCH_STATES formulas: unknown
}

Solution :: struct {
	status: Solve_Status,
	// When Solved: applied in order with apply_move, each to the formula the
	// previous one produced (so each `at` is a node of that formula), they
	// turn start into a formula that is_solved accepts as the goal.
	moves:  [MAX_SOLUTION_MOVES]Move,
	count:  int,
	states: int, // distinct formulas visited, for tuning search limits
}

// A shortest solution: no sequence of fewer moves reaches the goal. Among
// several shortest ones, the same one is returned every time. `max_moves` is
// clamped to MAX_SOLUTION_MOVES. Equivalence is checked first, so a goal that
// means something else costs no search. Scratch memory comes from `allocator`
// and is freed before returning.
solve :: proc(start, goal: Formula, max_moves: int, allocator := context.allocator) -> Solution {
	start, goal := start, goal
	if !has_node(&start, start.root) || !has_node(&goal, goal.root) { return {status = .Empty} }
	if same_formula(start, goal) { return {status = .Solved, states = 1} }
	if !check_equivalence(start, goal).equivalent { return {status = .Not_Equivalent} }
	depth_limit := clamp(max_moves, 0, MAX_SOLUTION_MOVES)

	// States are kept as canonical text: format_formula is one-to-one on
	// trees, and a few dozen bytes per state beat a whole arena. `states` is
	// in breadth-first order, so it is also the queue.
	strings_arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&strings_arena, allocator, allocator)
	defer mem.dynamic_arena_destroy(&strings_arena)
	text_allocator := mem.dynamic_arena_allocator(&strings_arena)
	states := make([dynamic]State, allocator)
	defer delete(states)
	seen := make(map[string]int, allocator)
	defer delete(seen)

	buf: [TEXT_CAP]u8
	goal_text := strings.clone(format_formula(goal, buf[:]), text_allocator)
	first := strings.clone(format_formula(start, buf[:]), text_allocator)
	append(&states, State{text = first, parent = -1})
	seen[first] = 0

	for i := 0; i < len(states); i += 1 {
		if states[i].depth >= depth_limit { continue }
		f, _ := parse_formula(states[i].text)
		for node in 0 ..< f.count {
			moves := valid_moves(f, Formula_Id(node))
			for m in moves.items[:moves.count] {
				result := apply_move(f, m)
				if result.error != .None { continue } 	// too big to fit: not a state
				text := format_formula(result.formula, buf[:])
				if text in seen { continue }
				if len(states) >= MAX_SEARCH_STATES {
					return {status = .Search_Limit, states = len(states)}
				}
				owned := strings.clone(text, text_allocator)
				append(
					&states,
					State{text = owned, parent = i, move = m, depth = states[i].depth + 1},
				)
				seen[owned] = len(states) - 1
				if owned == goal_text { return solution_to(start, states[:], len(states) - 1) }
			}
		}
	}
	return {status = .No_Solution, states = len(states)}
}

// A canonical formula's text always fits: at most MAX_NODES symbols of up to
// three bytes, plus spaces and brackets.
@(private = "file")
TEXT_CAP :: MAX_NODES * 8

@(private = "file")
State :: struct {
	text:   string, // canonical text of the formula
	parent: int, // index of the state it was reached from; -1 for the start
	move:   Move, // the move from the parent, with `at` in the PARSED parent
	depth:  int, // moves from the start
}

// Walks back from the goal state and turns the path into moves that replay
// from `start` as the caller built it. A state's move names its node in the
// parsed parent, whose arena may be laid out differently from the formula
// apply_move produced, so each node is carried over by its path from the root.
@(private = "file")
solution_to :: proc(start: Formula, states: []State, goal_index: int) -> (s: Solution) {
	s.status = .Solved
	s.states = len(states)
	s.count = states[goal_index].depth
	k := s.count
	for i := goal_index; states[i].parent >= 0; i = states[i].parent {
		k -= 1
		s.moves[k] = states[i].move
	}
	// Replay forward along the chain of states, start first.
	f := start
	chain: [MAX_SOLUTION_MOVES + 1]int
	n := s.count
	for i := goal_index; i >= 0; i = states[i].parent {
		chain[n] = i
		n -= 1
	}
	for step in 0 ..< s.count {
		parsed, _ := parse_formula(states[chain[step]].text)
		path, length := node_path(&parsed, s.moves[step].at)
		s.moves[step].at = follow_path(&f, path[:length])
		f = apply_move(f, s.moves[step]).formula
	}
	return
}

@(private = "file")
Step :: enum u8 {
	Left,
	Right,
	Operand,
}

// The steps from the root down to `target`; length 0 for the root itself.
@(private = "file")
node_path :: proc(f: ^Formula, target: Formula_Id) -> (path: [MAX_NODES]Step, length: int) {
	find :: proc(
		f: ^Formula,
		id, target: Formula_Id,
		path: ^[MAX_NODES]Step,
		depth: int,
	) -> (
		int,
		bool,
	) {
		if id == target { return depth, true }
		if !has_node(f, id) || depth >= MAX_NODES { return 0, false }
		switch n in f.nodes[id] {
		case Not:
			path[depth] = .Operand
			return find(f, n.operand, target, path, depth + 1)
		case Bin:
			path[depth] = .Left
			if d, ok := find(f, n.left, target, path, depth + 1); ok { return d, true }
			path[depth] = .Right
			return find(f, n.right, target, path, depth + 1)
		case Var, Const:
		}
		return 0, false
	}
	length, _ = find(f, f.root, target, &path, 0)
	return
}

@(private = "file")
follow_path :: proc(f: ^Formula, path: []Step) -> Formula_Id {
	id := f.root
	for step in path {
		switch n in f.nodes[id] {
		case Not: id = n.operand
		case Bin: id = step == .Left ? n.left : n.right
		case Var, Const: return NO_FORMULA
		}
	}
	return id
}
