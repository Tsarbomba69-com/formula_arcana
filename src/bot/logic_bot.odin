package bot

// ============================================================================
// What the bot checks its own way on the LOGIC screen: tile selection, and the
// engine's oracles after a move (meaning kept, law named, the banner). The
// flows that use them are bot.odin's; LOGIC solves along the HINT line, which
// must reach the goal in exactly the puzzle's par.
// ============================================================================

import "../features"
import "../logic"
import "core:strings"

@(private)
logic_text :: proc(f: logic.Formula) -> string {
	buf: [logic.LABEL_CAP * 2]u8
	return strings.clone(logic.format_formula(f, buf[:]), context.temp_allocator)
}

// Every tile selects the part it names, and clicking it again goes back to the
// whole formula; an unsolved formula offers a move at some tile.
@(private)
logic_check_state :: proc(run: ^Run, s: ^features.Logic_Gameplay_State, path: string) {
	w := &s.workspace
	current := features.logic_workspace_current(w)
	g_quiet += 1
	defer g_quiet -= 1

	offered := 0
	for tile in 0 ..< s.tile_node_count {
		probe := bot_clone(s).(^features.Logic_Gameplay_State)
		defer bot_release(probe)
		node := probe.tiles.items[tile].node
		want := node == probe.workspace.selection ? current.root : node
		_ = bot_click(probe, probe.tile_nodes[tile])
		if probe.workspace.selection != want {
			bot_fail(
				run,
				path,
				.Selection,
				"tile %d (%q) selected node %d, expected %d",
				tile,
				probe.tiles.items[tile].text,
				probe.workspace.selection,
				want,
			)
			continue
		}
		if probe.move_node_count != probe.workspace.moves.count {
			bot_fail(
				run,
				path,
				.Selection,
				"%d cards for the %d moves of tile %d",
				probe.move_node_count,
				probe.workspace.moves.count,
				tile,
			)
		}
		offered += probe.workspace.moves.count
		if want != current.root {
			_ = bot_click(probe, probe.tile_nodes[tile])
			if probe.workspace.selection != current.root {
				bot_fail(
					run,
					path,
					.Selection,
					"clicking tile %d (%q) again kept node %d selected",
					tile,
					probe.tiles.items[tile].text,
					probe.workspace.selection,
				)
			}
		}
	}
	if !features.logic_workspace_solved(w) && offered == 0 {
		bot_fail(run, path, .Dead_End, "%q offers no move but is not solved", logic_text(current))
	}
}

// After Apply: history names the move and its law; the result still means
// the goal, prints and parses back, and fits the slate.
@(private)
logic_check_result :: proc(
	run: ^Run,
	s: ^features.Logic_Gameplay_State,
	path, name, after_text: string,
) {
	w := &s.workspace
	after := features.logic_workspace_current(w)
	entry := &w.entries[w.entry_count - 1]
	law := logic.describe_move(w.entries[w.entry_count - 2].formula, entry.move).law
	if entry.title != name || entry.note != law {
		bot_fail(run, path, .Apply, "history reads %q / %q", entry.title, entry.note)
	}
	if !logic.check_equivalence(after, run.goal).equivalent {
		bot_fail(run, path, .Equivalence, "%q no longer means %q", after_text, run.target)
	}
	if reparsed, err := logic.parse_formula(after_text); err != .None {
		bot_fail(run, path, .Round_Trip, "%q does not parse back: %v", after_text, err)
	} else if logic_text(reparsed) != after_text {
		bot_fail(run, path, .Round_Trip, "%q reparses as %q", after_text, logic_text(reparsed))
	}
	if tiles := logic.formula_tiles(after); tiles.count > features.LOGIC_MAX_TILES {
		bot_fail(run, path, .Capacity, "%q needs %d tiles", after_text, tiles.count)
	}
}

// Whether the move just applied plays forward.
@(private)
logic_move_animated :: proc(s: ^features.Logic_Gameplay_State) -> bool {
	a := &s.animation
	return a.kind == .Move && a.playback == .Forward && a.duration > 0
}

// A move plays under its law's name.
@(private)
logic_check_animation :: proc(run: ^Run, s: ^features.Logic_Gameplay_State, path, name: string) {
	if s.animation.caption != name {
		bot_fail(run, path, .Animated, "the banner reads %q", s.animation.caption)
	}
}
