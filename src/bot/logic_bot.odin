package bot

// ============================================================================
// The testing bot on the LOGIC screen. Same idea as bot.odin: play every
// LOGIC puzzle through input only (tile clicks, move cards, Apply, HINT,
// Undo, frame ticks) and check general rules on every step: along the line
// the hints give, and every move a player can reach off it.
//
// The line it solves on is the HINT button's: following it must reach the
// goal in exactly the puzzle's par.
// ============================================================================

import "../features"
import "../logic"
import "../shared"
import "core:fmt"
import "core:strings"

// Moves explored off the solving line at every state on it. LOGIC states
// offer more moves than algebra ones (any part of any formula), so the CI run
// explores one level less than BOT_EXPLORE_DEPTH.
BOT_LOGIC_EXPLORE_DEPTH :: 1

// ---- Input (what a player does) -------------------------------------------------

@(private = "file")
logic_center :: proc(s: ^features.Logic_Gameplay_State, node: int) -> shared.Vec2 {
	r := s.tree.nodes[node].rect
	return {(r.x + r.w / 2) * s.viewport.scale, (r.y + r.h / 2) * s.viewport.scale}
}

@(private = "file")
logic_click :: proc(s: ^features.Logic_Gameplay_State, node: int) {
	p := logic_center(s, node)
	if bot_watching() {
		// Headed: the cursor glides over (hovering what it passes), presses, releases.
		status := &g_watcher.status
		from := status.pointer
		for i in 1 ..= BOT_GLIDE_FRAMES {
			t := f32(i) / BOT_GLIDE_FRAMES
			status.pointer = from + (p - from) * (t * t * (3 - 2 * t))
			_ = features.update_logic_gameplay(s, {shared.Mouse_Input{position = status.pointer}})
			bot_show_screen(s)
		}
		status.pointer_down = true
		_ = features.update_logic_gameplay(
			s,
			{shared.Mouse_Input{position = p, pressed = true, down = true}},
		)
		for _ in 0 ..< BOT_PRESS_FRAMES {
			_ = features.update_logic_gameplay(s, {shared.Mouse_Input{position = p, down = true}})
			bot_show_screen(s)
		}
		status.pointer_down = false
		_ = features.update_logic_gameplay(s, {shared.Mouse_Input{position = p, released = true}})
		bot_show_screen(s)
		return
	}
	_ = features.update_logic_gameplay(s, {shared.Mouse_Input{position = p, pressed = true}})
	_ = features.update_logic_gameplay(s, {shared.Mouse_Input{position = p, released = true}})
}

@(private = "file")
logic_key :: proc(s: ^features.Logic_Gameplay_State, key: shared.Nav_Key) {
	_ = features.update_logic_gameplay(s, {shared.Key_Input{key}})
	bot_show_screen(s)
}

@(private = "file")
logic_tick :: proc(s: ^features.Logic_Gameplay_State, dt: f32) {
	_ = features.update_logic_gameplay(s, {shared.Tick_Input{dt = dt}})
	bot_show_screen(s)
}

// Scrolls the moves panel until move card `index` is visible, as a player would.
@(private = "file")
logic_reveal_card :: proc(s: ^features.Logic_Gameplay_State, index: int) -> bool {
	view := features.gp_moves_view_rect(s.origin_x)
	for _ in 0 ..< 32 {
		r := s.tree.nodes[s.move_nodes[index]].rect
		center := shared.Vec2{r.x + r.w / 2, r.y + r.h / 2}
		if shared.contains_point(view, center) { return true }
		wheel: f32 = center.y > view.y + view.h ? -1 : 1
		over := shared.Vec2{view.x + view.w / 2, view.y + view.h / 2} * s.viewport.scale
		_ = features.update_logic_gameplay(s, {shared.Mouse_Input{position = over, wheel = wheel}})
		if bot_watching() { g_watcher.status.pointer = over }
		for _ in 0 ..< 4 { bot_show_screen(s) }
	}
	return false
}

// Plays the current animation to its end; false if it never ends.
@(private = "file")
logic_settle :: proc(s: ^features.Logic_Gameplay_State) -> bool {
	for _ in 0 ..< 60 * 30 {
		if s.animation.kind == .None { return true }
		logic_tick(s, BOT_FRAME)
	}
	return false
}

@(private = "file")
logic_draw :: proc(s: ^features.Logic_Gameplay_State, ctx: features.Context, frame: ^Frame) {
	frame.count = 0
	frame.used = 0
	frame.scale = max(ctx.viewport.scale, 0.001)
	previous := context.user_ptr
	context.user_ptr = rawptr(frame)
	defer context.user_ptr = previous
	features.draw_logic_gameplay(s, ctx)
}

// ---- Helpers --------------------------------------------------------------------

// Frees a probe copy. The headed watcher re-shows the last state it was shown
// when a rule breaks, so it must never be left pointing at a freed copy.
@(private = "file")
logic_release :: proc(s: ^features.Logic_Gameplay_State) {
	if shown, ok := g_last_shown.(^features.Logic_Gameplay_State); ok && shown == s {
		g_last_shown = nil
	}
	free(s)
}

@(private = "file")
logic_text :: proc(f: logic.Formula) -> string {
	buf: [logic.LABEL_CAP * 2]u8
	return strings.clone(logic.format_formula(f, buf[:]), context.temp_allocator)
}

@(private = "file")
logic_current_text :: proc(s: ^features.Logic_Gameplay_State) -> string {
	return logic_text(features.logic_workspace_current(&s.workspace))
}

@(private = "file")
logic_key_of :: proc(source: string, m: logic.Move) -> string {
	return fmt.tprintf("%s|%v", source, m)
}

// ---- Per-state checks ---------------------------------------------------------------

// Every tile selects the part it names, and clicking it again goes back to the
// whole formula; an unsolved formula offers a move at some tile.
@(private = "file")
logic_check_state :: proc(run: ^Run, s: ^features.Logic_Gameplay_State, path: string) {
	run.report.states += 1
	w := &s.workspace
	current := features.logic_workspace_current(w)
	solved := features.logic_workspace_solved(w)
	g_quiet += 1
	defer g_quiet -= 1

	offered := 0
	for tile in 0 ..< s.tile_node_count {
		probe := new_clone(s^)
		defer logic_release(probe)
		node := probe.tiles.items[tile].node
		want := node == probe.workspace.selection ? current.root : node
		logic_click(probe, probe.tile_nodes[tile])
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
			logic_click(probe, probe.tile_nodes[tile])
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
	if !solved && offered == 0 {
		bot_fail(run, path, .Dead_End, "%q offers no move but is not solved", logic_text(current))
	}
}

// ---- Per-move checks --------------------------------------------------------------

// `s` has a selected move card; applies it through the Apply button and checks
// every oracle. On return `s` holds the settled result.
@(private = "file")
logic_check_move :: proc(
	run: ^Run,
	s: ^features.Logic_Gameplay_State,
	goal: logic.Formula,
	parent: string,
) -> bool {
	w := &s.workspace
	move := w.moves.items[w.selected_move]
	before := features.logic_workspace_current(w)
	before_text := logic_text(before)
	view := logic.describe_move(before, move)
	path := bot_join(parent, view.name)
	if g_watcher != nil { g_watcher.status.path = path }
	want := logic.apply_move(before, move)
	step := features.logic_workspace_step(w)
	run.report.transitions += 1
	run.report.rules[move.rule] += 1

	still_before := &run.frames[0]
	logic_draw(s, run.ctx, still_before)

	logic_click(s, s.apply_node)

	// Apply commits exactly the selected move, and history says which.
	if features.logic_workspace_step(w) != step + 1 {
		bot_fail(run, path, .Apply, "Apply on %q did not add a step", before_text)
		return false
	}
	after := features.logic_workspace_current(w)
	after_text := logic_text(after)
	if want.error != .None || after_text != logic_text(want.formula) {
		bot_fail(
			run,
			path,
			.Apply,
			"result %q, the engine says %q",
			after_text,
			logic_text(want.formula),
		)
	}
	entry := &w.entries[w.entry_count - 1]
	if entry.title != view.name || entry.note != view.law {
		bot_fail(run, path, .Apply, "history reads %q / %q", entry.title, entry.note)
	}

	// The move keeps the formula's meaning, so the goal is still reachable.
	if !logic.check_equivalence(after, goal).equivalent {
		bot_fail(run, path, .Equivalence, "%q no longer means %q", after_text, run.target)
	}

	// Printing then parsing gives the same formula; it fits the slate.
	if reparsed, err := logic.parse_formula(after_text); err != .None {
		bot_fail(run, path, .Round_Trip, "%q does not parse back: %v", after_text, err)
	} else if logic_text(reparsed) != after_text {
		bot_fail(run, path, .Round_Trip, "%q reparses as %q", after_text, logic_text(reparsed))
	}
	if tiles := logic.formula_tiles(after); tiles.count > features.LOGIC_MAX_TILES {
		bot_fail(run, path, .Capacity, "%q needs %d tiles", after_text, tiles.count)
	}

	// Every move animates under its law's name, and its edges match the
	// formulas on either side.
	a := &s.animation
	animated := a.kind == .Move && a.playback == .Forward && a.duration > 0
	if !animated {
		bot_fail(run, path, .Animated, "%v on %q plays no animation", move.rule, before_text)
	} else {
		if a.caption != view.name {
			bot_fail(run, path, .Animated, "the banner reads %q", a.caption)
		}
		first := &run.frames[1]
		logic_draw(s, run.ctx, first)
		bot_expect_continuous(
			run,
			path,
			.Start_Continuity,
			"first frame vs before",
			s.origin_x,
			first,
			still_before,
		)
		for fraction in ([?]f32{0.25, 0.5, 0.75}) {
			for a.kind != .None && a.elapsed < a.duration * fraction { logic_tick(s, BOT_FRAME) }
			logic_draw(s, run.ctx, &run.frames[2]) // must not crash mid-animation
		}
		for a.kind != .None && a.elapsed + BOT_FRAME < a.duration { logic_tick(s, BOT_FRAME) }
		if a.kind != .None { logic_draw(s, run.ctx, &run.frames[2]) }
	}
	if !logic_settle(s) {
		bot_fail(run, path, .Settles, "the %v animation never ends", move.rule)
		return false
	}
	still_after := &run.frames[3]
	logic_draw(s, run.ctx, still_after)
	if animated {
		// frames[2] still holds the last animated frame drawn above.
		bot_expect_continuous(
			run,
			path,
			.End_Continuity,
			"last frame vs after",
			s.origin_x,
			&run.frames[2],
			still_after,
		)
	}

	// Undo restores the formula and rewinds this move under its name.
	undo := new_clone(s^)
	defer logic_release(undo)
	logic_key(undo, .Undo)
	switch {
	case logic_current_text(undo) != before_text:
		bot_fail(
				run,
				path,
				.Undo,
				"undo gives %q, expected %q",
				logic_current_text(undo),
				before_text,
			)
	case undo.animation.kind != .Move || undo.animation.playback != .Rewind:
		bot_fail(run, path, .Undo, "undo of %v plays no rewind", move.rule)
	case undo.animation.caption != view.name:
		bot_fail(run, path, .Undo, "the rewind banner reads %q", undo.animation.caption)
	case !logic_settle(undo): bot_fail(run, path, .Undo, "the rewind of %v never ends", move.rule)
	}
	return true
}

// Every move a player can reach from any tile, applied on a copy and checked;
// recurses `depth - 1` more moves from each result.
@(private = "file")
logic_explore :: proc(
	run: ^Run,
	s: ^features.Logic_Gameplay_State,
	goal: logic.Formula,
	path: string,
	depth: int,
) {
	if depth <= 0 || features.logic_workspace_solved(&s.workspace) { return }
	source := logic_current_text(s)
	for tile in 0 ..< s.tile_node_count {
		if bot_stopped() { return }
		// Which cards this tile lists, found on a copy nobody sees.
		scoped := new_clone(s^)
		defer logic_release(scoped)
		g_quiet += 1
		logic_click(scoped, scoped.tile_nodes[tile])
		g_quiet -= 1
		for card in 0 ..< scoped.move_node_count {
			if bot_stopped() { return }
			move := scoped.workspace.moves.items[card]
			key := logic_key_of(source, move)
			if key in run.seen { continue }
			run.seen[key] = true

			// Played from the parent state, as a player would: tile, card, Apply.
			bot_status(path, true)
			chosen := new_clone(s^)
			defer logic_release(chosen)
			logic_click(chosen, chosen.tile_nodes[tile])
			if !logic_reveal_card(chosen, card) {
				bot_fail(
					run,
					path,
					.Apply,
					"move card %d of tile %d cannot be scrolled into view",
					card,
					tile,
				)
				continue
			}
			logic_click(chosen, chosen.move_nodes[card])
			if chosen.workspace.selected_move != card {
				bot_fail(
					run,
					path,
					.Apply,
					"clicking move card %d selected %d",
					card,
					chosen.workspace.selected_move,
				)
				continue
			}
			name :=
				logic.describe_move(features.logic_workspace_current(&chosen.workspace), move).name
			if logic_check_move(run, chosen, goal, path) {
				logic_check_state(run, chosen, bot_join(path, name))
				logic_explore(run, chosen, goal, bot_join(path, name), depth - 1)
			}
		}
	}
}

// Plays the hinted move the way a player would: HINT, then Apply. Checks that
// HINT picks the solver's move and that some tile lists it too. Returns the
// move's name.
@(private = "file")
logic_play_hint :: proc(
	run: ^Run,
	s: ^features.Logic_Gameplay_State,
	goal: logic.Formula,
	path: string,
) -> (
	name: string,
	ok: bool,
) {
	current := features.logic_workspace_current(&s.workspace)
	hint, has_hint := features.logic_workspace_hint(&s.workspace)
	if !has_hint {
		bot_fail(run, path, .Solvable, "no hint from %q", logic_text(current))
		return
	}
	name = logic.describe_move(current, hint).name

	// A player can also reach it by hand: some tile lists it.
	reachable := false
	g_quiet += 1
	scan: for tile in 0 ..< s.tile_node_count {
		scoped := new_clone(s^)
		defer logic_release(scoped)
		logic_click(scoped, scoped.tile_nodes[tile])
		for m in scoped.workspace.moves.items[:scoped.workspace.moves.count] {
			if m == hint {
				reachable = true
				break scan
			}
		}
	}
	g_quiet -= 1
	if !reachable {
		bot_fail(
			run,
			path,
			.Recommended_Reachable,
			"no tile of %q lists the hinted %q",
			logic_text(current),
			name,
		)
	}

	// HINT selects that move, applying nothing.
	bot_status(bot_join(path, name), false)
	played := new_clone(s^)
	defer logic_release(played)
	step := features.logic_workspace_step(&played.workspace)
	logic_click(played, played.hint_node)
	w := &played.workspace
	if w.selected_move < 0 ||
	   w.selected_move >= w.moves.count ||
	   w.moves.items[w.selected_move] != hint {
		bot_fail(run, path, .Hint, "HINT did not select the hinted %q", name)
		return
	}
	if features.logic_workspace_step(w) != step {
		bot_fail(run, path, .Hint, "HINT applied a move")
		return
	}
	// The hinted card is on show, scrolled into view if need be.
	card := played.tree.nodes[played.move_nodes[w.selected_move]].rect
	if !shared.contains_point(
		features.gp_moves_view_rect(played.origin_x),
		{card.x + card.w / 2, card.y + card.h / 2},
	) {
		bot_fail(run, path, .Hint, "HINT picked the %q card but left it out of view", name)
		return
	}

	// Checked like any other move, unless exploring already did.
	key := logic_key_of(logic_text(current), hint)
	if key not_in run.seen {
		run.seen[key] = true
		if !logic_check_move(run, played, goal, path) { return }
	} else {
		logic_click(played, played.apply_node)
		if features.logic_workspace_step(w) != step + 1 {
			bot_fail(run, path, .Apply, "Apply did not commit the hinted %q", name)
			return
		}
		if !logic_settle(played) { return }
	}
	run.report.hints += 1
	s^ = played^
	return name, true
}

// Plays LOGIC puzzle `index` to the end along the hints, checking every
// oracle on the way and exploring `depth` moves off the line at each state.
play_logic_puzzle :: proc(
	report: ^Report,
	index: int,
	depth := BOT_LOGIC_EXPLORE_DEPTH,
	ctx: Maybe(features.Context) = nil,
) {
	play_logic(report, features.PUZZLES[index], depth, ctx)
}

// Plays `puzzle`, which need not be in the catalog (tests pass edited copies).
play_logic :: proc(
	report: ^Report,
	puzzle: features.Puzzle,
	depth := BOT_LOGIC_EXPLORE_DEPTH,
	ctx: Maybe(features.Context) = nil,
) {
	run := Run {
		report = report,
		ctx    = ctx.? or_else bot_context(),
		puzzle = puzzle,
		form   = features.CATEGORIES[puzzle.category].goal_form,
		target = puzzle.goal,
		frames = new([4]Frame),
	}
	run.seen.allocator = context.temp_allocator
	defer free(run.frames)
	goal, goal_err := logic.parse_formula(puzzle.goal)
	if goal_err != .None {
		bot_fail(&run, "", .Start, "goal %q does not parse: %v", puzzle.goal, goal_err)
		return
	}

	s := new(features.Logic_Gameplay_State)
	defer logic_release(s)
	defer g_last_shown = nil
	s^ = features.init_logic_gameplay(&run.ctx, puzzle, features.run_info_for({}))
	if s.workspace.entry_count == 0 {
		bot_fail(&run, "", .Start, "%q does not open", puzzle.start)
		return
	}

	path := ""
	bot_status(path, false)
	bot_show_screen(s)
	for _ in 0 ..< features.MAX_HISTORY - 1 {
		if features.logic_workspace_solved(&s.workspace) || bot_stopped() { break }
		logic_check_state(&run, s, path)
		logic_explore(&run, s, goal, path, depth)
		if bot_stopped() { break }
		name, ok := logic_play_hint(&run, s, goal, path)
		if !ok { break }
		path = bot_join(path, name)
	}
	if bot_stopped() { return } 	// the watcher skipped or quit: no verdict

	if !features.logic_workspace_solved(&s.workspace) {
		bot_fail(&run, path, .Solvable, "stuck at %q, goal %q", logic_current_text(s), run.target)
		return
	}
	step := features.logic_workspace_step(&s.workspace)
	if step != puzzle.par {
		bot_fail(&run, path, .Par, "the hints took %d moves, par is %d", step, puzzle.par)
	}
	if s.workspace.moves.count != 0 || s.move_node_count != 0 {
		bot_fail(
			&run,
			path,
			.Solved_State,
			"a solved puzzle lists %d moves",
			s.workspace.moves.count,
		)
	}
	logic_click(s, s.apply_node)
	logic_click(s, s.hint_node)
	if features.logic_workspace_step(&s.workspace) != step {
		bot_fail(&run, path, .Solved_State, "Apply or HINT changed a solved puzzle")
	}
	// Headed: linger on the solved puzzle for a second.
	if g_watcher != nil {
		for _ in 0 ..< 60 { logic_tick(s, BOT_FRAME) }
	}
}
