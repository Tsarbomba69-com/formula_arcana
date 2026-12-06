package engine

import "core:mem"
import "core:strings"

// ============================================================================
// The bookkeeping of a bounded breadth-first search for a shortest sequence
// of moves: every state visited is remembered by a canonical text key (each
// engine's printer is one-to-one on what the player sees), with the state it
// was reached from and the move that reached it, up to a limit on states.
// The engine runs the loop and keeps whatever it needs to expand a state
// (algebra: the current layer of whole equations; logic: nothing, it re-parses
// the key); this keeps the keys, the parent links and the path back.
// ============================================================================

MAX_SOLUTION_MOVES :: 16

// Empty comes first, so a zero-value Solution never reads as Solved.
Solve_Status :: enum {
	Empty, // the start or goal is missing (zero value, overflowed)
	Solved, // `moves` take the start to the goal (none when it already is)
	Not_Equivalent, // no sequence can exist: start and goal mean different things
	No_Solution, // every sequence of up to the move limit was tried
	Search_Limit, // gave up after the state limit: unknown
}

Solution :: struct($Move: typeid) {
	status: Solve_Status,
	// When Solved: applied in order, each to the state the previous one
	// produced, they take the start to the goal.
	moves:  [MAX_SOLUTION_MOVES]Move,
	count:  int,
	states: int, // distinct states visited, for tuning search limits
}

Search_Node :: struct($Move: typeid) {
	key:    string, // canonical text, owned by the search
	parent: int, // the node it was reached from; -1 for the start
	move:   Move, // the move from the parent
	depth:  int, // moves from the start
}

// Nodes are in the order visited, so for a breadth-first loop they are also
// the queue. Keep a Search where search_init put it: its arena is in place.
Search :: struct($Move: typeid) {
	nodes: [dynamic]Search_Node(Move),
	limit: int,
	seen:  map[string]struct{},
	arena: mem.Dynamic_Arena,
}

Visit :: enum {
	New, // a state not seen before, now node `index`
	Seen, // already visited: skip it
	Limit, // new, but the search already holds `limit` states: stop
}

// Starts a search at the state with key `start` (node 0), allowed at most
// `limit` states. Memory comes from `allocator`; search_destroy frees it.
search_init :: proc(s: ^Search($Move), start: string, limit: int, allocator := context.allocator) {
	mem.dynamic_arena_init(&s.arena, allocator, allocator)
	s.nodes = make([dynamic]Search_Node(Move), allocator)
	s.seen = make(map[string]struct{}, allocator)
	s.limit = limit
	owned := strings.clone(start, mem.dynamic_arena_allocator(&s.arena))
	append(&s.nodes, Search_Node(Move){key = owned, parent = -1})
	s.seen[owned] = {}
}

search_destroy :: proc(s: ^Search($Move)) {
	delete(s.nodes)
	delete(s.seen)
	mem.dynamic_arena_destroy(&s.arena)
}

// Records reaching the state `key` from node `parent` by `move`. The key is
// copied, so it may alias a scratch buffer.
search_visit :: proc(
	s: ^Search($Move),
	key: string,
	parent: int,
	move: Move,
) -> (
	index: int,
	visit: Visit,
) {
	if key in s.seen { return -1, .Seen }
	if len(s.nodes) >= s.limit { return -1, .Limit }
	owned := strings.clone(key, mem.dynamic_arena_allocator(&s.arena))
	append(
		&s.nodes,
		Search_Node(Move) {
			key = owned,
			parent = parent,
			move = move,
			depth = s.nodes[parent].depth + 1,
		},
	)
	s.seen[owned] = {}
	return len(s.nodes) - 1, .New
}

// The moves along the chain from the start to node `goal`, in order. The
// engine keeps every depth within MAX_SOLUTION_MOVES.
search_solution :: proc(s: ^Search($Move), goal: int) -> (solution: Solution(Move)) {
	solution.status = .Solved
	solution.states = len(s.nodes)
	solution.count = s.nodes[goal].depth
	k := solution.count
	for i := goal; s.nodes[i].parent >= 0; i = s.nodes[i].parent {
		k -= 1
		solution.moves[k] = s.nodes[i].move
	}
	return
}

// A search that ended without a solution (No_Solution or Search_Limit).
search_stopped :: proc(s: ^Search($Move), status: Solve_Status) -> Solution(Move) {
	return {status = status, states = len(s.nodes)}
}
