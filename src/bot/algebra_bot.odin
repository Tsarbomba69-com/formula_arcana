package bot

// ============================================================================
// What the bot checks its own way on the Transformation screen: the category
// tabs, the engine's oracles after a move, the balance chip's merge target,
// where HINT puts the selection, and the line it first solves on (the
// recommended moves, picked by hand). The flows that use them are bot.odin's.
// ============================================================================

import "../algebra"
import "../features"
import "core:fmt"
import "core:strings"

// No dead end; each tab lists exactly its category's moves, and clicking it
// again clears the filter.
@(private)
algebra_check_state :: proc(run: ^Run, s: ^features.Gameplay_State, path: string) {
	current := features.workspace_current(&s.workspace)
	if !features.workspace_solved(&s.workspace) && algebra.valid_moves(current).count == 0 {
		bot_fail(run, path, .Dead_End, "%q offers no move but is not solved", bot_text(current))
	}

	g_quiet += 1
	defer g_quiet -= 1
	for category in features.Category {
		probe := bot_clone(s).(^features.Gameplay_State)
		defer bot_release(probe)
		_ = bot_click(probe, probe.tab_nodes[category])
		filter, filtered := probe.workspace.filter.?
		if !filtered || filter != category {
			bot_fail(run, path, .Filter, "%v tab did not set the filter", category)
			continue
		}
		for m in probe.workspace.moves.items[:probe.workspace.moves.count] {
			if features.move_category(m.kind) != category {
				bot_fail(run, path, .Filter, "%v tab lists %v", category, m.kind)
			}
		}
		want := features.workspace_category_move_count(&probe.workspace, category)
		if probe.workspace.moves.count != want || probe.move_node_count != want {
			bot_fail(
				run,
				path,
				.Filter,
				"%v tab lists %d moves (%d cards), expected %d",
				category,
				probe.workspace.moves.count,
				probe.move_node_count,
				want,
			)
		}
		_ = bot_click(probe, probe.tab_nodes[category])
		if probe.workspace.filter != nil {
			bot_fail(run, path, .Filter, "clicking the active %v tab kept the filter", category)
		}
	}
}

// After Apply: history names the move; the result still solves to the
// puzzle's answer, prints and parses back, and fits the tiles.
@(private)
algebra_check_result :: proc(
	run: ^Run,
	s: ^features.Gameplay_State,
	path, name, after_text: string,
) {
	after := features.workspace_current(&s.workspace)
	if title, _ := bot_last_entry(s); title != name {
		bot_fail(run, path, .Apply, "history reads %q", title)
	}
	if target, ok := algebra.infer_target(after); !ok || bot_text(target) != run.target {
		bot_fail(run, path, .Equivalence, "%q no longer solves to %q", after_text, run.target)
	}
	if reparsed, err := features.parse_start(after_text, run.form); err != .None {
		bot_fail(run, path, .Round_Trip, "%q does not parse back: %v", after_text, err)
	} else if bot_text(reparsed) != after_text {
		bot_fail(run, path, .Round_Trip, "%q reparses as %q", after_text, bot_text(reparsed))
	}
	if tokens := algebra.tokenize(after); tokens.count >= algebra.MAX_TOKENS {
		bot_fail(run, path, .Capacity, "%q needs %d+ tiles", after_text, tokens.count)
	}
}

// Whether the move just applied plays a real animation (not the placeholder).
@(private)
algebra_move_animated :: proc(s: ^features.Gameplay_State) -> bool {
	a := &s.formula_animation
	_, no_animation := a.payload.(features.Gameplay_No_Animation)
	return a.payload != nil && !no_animation && a.duration > 0
}

// A balance move's chip merges into a term that changes in the result.
@(private)
algebra_check_animation :: proc(run: ^Run, s: ^features.Gameplay_State, path, after_text: string) {
	balance, is_balance := s.formula_animation.payload.(features.Gameplay_Balance_Animation)
	if !is_balance || balance.merge_lo < 0 { return }
	// The merged term absorbs the chip, so it must change as a whole ("2x" →
	// "1/2x" keeps its x tile, but not every tile).
	unchanged := true
	for k in balance.merge_lo ..= balance.merge_hi {
		if balance.alignment.source_to_result[k] < 0 { unchanged = false }
	}
	// A flipped sign changes the term too: "2x" → "−2x" keeps both tiles.
	if first := balance.alignment.source_to_result[balance.merge_lo]; unchanged && first > 0 {
		sign := balance.result_tokens.items[first - 1]
		is_sign := algebra.label_str(&sign.text) == "+" || algebra.label_str(&sign.text) == "−"
		if sign.kind == .Operator && is_sign && !balance.alignment.result_matched[first - 1] {
			unchanged = false
		}
	}
	if unchanged {
		bot_fail(
			run,
			path,
			.Merge_Target,
			"the chip merges into tiles %d..%d, which are unchanged in %q",
			balance.merge_lo,
			balance.merge_hi,
			after_text,
		)
	}
}

// Whether the selection is what tile `tile` names: its term, or the operator.
@(private)
algebra_selects_tile :: proc(s: ^features.Gameplay_State, tile: int) -> bool {
	w := &s.workspace
	token := s.tokens.items[tile]
	if token.term != algebra.NO_EXPR {
		term, has_term := w.selection.?
		return has_term && term == token.term
	}
	return w.selected_op == tile
}

// Applies the recommended move the way a player would: select a tile whose
// cards list it, pick that card, Apply. Returns the move's name.
@(private)
algebra_play_recommended :: proc(
	run: ^Run,
	s: ^features.Gameplay_State,
	path: string,
) -> (
	name: string,
	ok: bool,
) {
	current := features.workspace_current(&s.workspace)
	all := algebra.valid_moves(current)
	if all.count == 0 { return }
	label := algebra.describe_move(current, all.items[0]).action
	name = strings.clone(algebra.label_str(&label), context.temp_allocator)
	key := bot_key_of(bot_text(current), all.items[0])

	tile, card := bot_tile_lists(s, -1, key)
	if tile < 0 {
		bot_fail(
			run,
			path,
			.Recommended_Reachable,
			"no tile of %q lists the recommended %q",
			bot_text(current),
			name,
		)
		return
	}

	// Then play it: tile, card, Apply.
	bot_status(bot_join(path, name), false)
	played := bot_clone(s)
	defer bot_release(played)
	_ = bot_click(played, bot_tile_node(played, tile))
	if !bot_reveal_card(played, card) {
		bot_fail(run, path, .Apply, "the recommended %q card cannot be scrolled into view", name)
		return
	}
	_ = bot_click(played, bot_frame(played).move_nodes[card])
	if !bot_commit(run, played, path, key, fmt.tprintf("the recommended %q", name)) { return }
	bot_adopt(s, played)
	return name, true
}
