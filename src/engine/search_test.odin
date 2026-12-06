package engine

import "core:testing"

// ============================================================================
// Feature: bounded breadth-first search bookkeeping
//   Rule: each distinct state key is visited once; the start is state 0 at
//         depth 0, and a state reached from parent p is one deeper. A visit
//         past the limit is refused. The solution is the chain of moves from
//         the start, in order.
// ============================================================================

@(test)
given_new_and_repeated_keys_when_visited_then_each_is_kept_once :: proc(t: ^testing.T) {
	s: Search(int)
	search_init(&s, "start", 10)
	defer search_destroy(&s)
	testing.expect_value(t, len(s.nodes), 1)
	testing.expect_value(t, s.nodes[0].parent, -1)
	testing.expect_value(t, s.nodes[0].depth, 0)

	key := [?]u8{'a'}
	index, visit := search_visit(&s, string(key[:]), 0, 7)
	testing.expect_value(t, visit, Visit.New)
	testing.expect_value(t, index, 1)
	testing.expect_value(t, s.nodes[1].depth, 1)
	testing.expect_value(t, s.nodes[1].move, 7)
	// The key is copied: the caller's buffer may change.
	key[0] = 'z'
	testing.expect_value(t, s.nodes[1].key, "a")

	_, visit = search_visit(&s, "a", 0, 8)
	testing.expect_value(t, visit, Visit.Seen)
	_, visit = search_visit(&s, "start", 1, 9)
	testing.expect_value(t, visit, Visit.Seen)
	testing.expect_value(t, len(s.nodes), 2)
}

@(test)
given_the_state_limit_when_a_new_key_is_visited_then_it_is_refused :: proc(t: ^testing.T) {
	s: Search(int)
	search_init(&s, "start", 2)
	defer search_destroy(&s)
	_, visit := search_visit(&s, "a", 0, 1)
	testing.expect_value(t, visit, Visit.New)
	_, visit = search_visit(&s, "b", 0, 2)
	testing.expect_value(t, visit, Visit.Limit)
	_, visit = search_visit(&s, "a", 0, 3)
	testing.expect_value(t, visit, Visit.Seen) // a known key is still known
	stopped := search_stopped(&s, .Search_Limit)
	testing.expect_value(t, stopped.status, Solve_Status.Search_Limit)
	testing.expect_value(t, stopped.states, 2)
	testing.expect_value(t, stopped.count, 0)
}

@(test)
given_a_chain_of_states_when_solved_then_the_moves_run_from_the_start_in_order :: proc(
	t: ^testing.T,
) {
	s: Search(int)
	search_init(&s, "start", 100)
	defer search_destroy(&s)
	a, _ := search_visit(&s, "a", 0, 10) // start -10-> a
	_, _ = search_visit(&s, "b", 0, 11) // a dead end
	c, _ := search_visit(&s, "c", a, 12) // a -12-> c
	d, _ := search_visit(&s, "d", c, 13) // c -13-> d
	solution := search_solution(&s, d)
	testing.expect_value(t, solution.status, Solve_Status.Solved)
	testing.expect_value(t, solution.count, 3)
	testing.expect_value(t, solution.states, 5)
	testing.expect_value(t, solution.moves[0], 10)
	testing.expect_value(t, solution.moves[1], 12)
	testing.expect_value(t, solution.moves[2], 13)
}

@(test)
given_the_start_when_solved_then_there_are_no_moves :: proc(t: ^testing.T) {
	s: Search(int)
	search_init(&s, "start", 100)
	defer search_destroy(&s)
	solution := search_solution(&s, 0)
	testing.expect_value(t, solution.status, Solve_Status.Solved)
	testing.expect_value(t, solution.count, 0)
}

@(test)
given_a_zero_value_solution_when_read_then_it_is_not_solved :: proc(t: ^testing.T) {
	solution: Solution(int)
	testing.expect_value(t, solution.status, Solve_Status.Empty)
}
