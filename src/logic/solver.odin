package logic

import "../engine"

// Finds a shortest sequence of moves that rewrites one formula into another.
// It checks that LOGIC puzzles can be completed (an equivalent goal is not
// always reachable: the simplifying laws only run Forward) and works out each
// puzzle's par. Later it can drive hints.
//
// The search space grows about five-fold with each move (every subformula can
// always gain ¬¬), so a search is bounded twice: by `max_moves` and by
// MAX_SEARCH_STATES distinct formulas. A typical 6-move puzzle visits a few
// thousand; proving there is no solution within 8 moves can take ~400,000.

MAX_SOLUTION_MOVES :: engine.MAX_SOLUTION_MOVES
MAX_SEARCH_STATES :: 100_000 // distinct formulas one search may visit

// Empty: a zero-value start or goal. Not_Equivalent: no sequence of moves can
// exist, the meanings differ.
Solve_Status :: engine.Solve_Status

// When Solved: applied in order with apply_move, each to the formula the
// previous one produced (so each `at` is a node of that formula), the moves
// turn start into a formula that is_solved accepts as the goal.
Solution :: engine.Solution(Move)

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

	// States are kept only as their canonical text (engine.Search's keys):
	// format_formula is one-to-one on trees, and a few dozen bytes per state
	// beat a whole arena. The nodes are in breadth-first order, so they are
	// also the queue; each is parsed back from its key to be expanded.
	buf, goal_buf: [TEXT_CAP]u8
	goal_text := format_formula(goal, goal_buf[:])
	search: engine.Search(Move)
	engine.search_init(&search, format_formula(start, buf[:]), MAX_SEARCH_STATES, allocator)
	defer engine.search_destroy(&search)

	for i := 0; i < len(search.nodes); i += 1 {
		if search.nodes[i].depth >= depth_limit { continue }
		f, _ := parse_formula(search.nodes[i].key)
		for node in 0 ..< f.count {
			moves := valid_moves(f, Formula_Id(node))
			for m in moves.items[:moves.count] {
				result := apply_move(f, m)
				if result.error != .None { continue } 	// too big to fit: not a state
				text := format_formula(result.formula, buf[:])
				state, visit := engine.search_visit(&search, text, i, m)
				switch visit {
				case .Seen: continue
				case .Limit: return engine.search_stopped(&search, .Search_Limit)
				case .New:
				}
				if text == goal_text { return solution_to(start, &search, state) }
			}
		}
	}
	return engine.search_stopped(&search, .No_Solution)
}

// A canonical formula's text always fits: at most MAX_NODES symbols of up to
// three bytes, plus spaces and brackets.
@(private = "file")
TEXT_CAP :: MAX_NODES * 8

// The path from the start to the goal node, as moves that replay from `start`
// as the caller built it. A node's move names its node in the parsed parent,
// whose arena may be laid out differently from the formula apply_move
// produced, so each node is carried over by its path from the root.
@(private = "file")
solution_to :: proc(start: Formula, search: ^engine.Search(Move), goal: int) -> (s: Solution) {
	s = engine.search_solution(search, goal)
	// Replay forward along the chain of nodes, start first.
	f := start
	chain: [MAX_SOLUTION_MOVES + 1]int
	n := s.count
	for i := goal; i >= 0; i = search.nodes[i].parent {
		chain[n] = i
		n -= 1
	}
	for step in 0 ..< s.count {
		parsed, _ := parse_formula(search.nodes[chain[step]].key)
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
