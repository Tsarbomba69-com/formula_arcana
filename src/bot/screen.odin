package bot

// ============================================================================
// Either puzzle screen, as the bot drives and reads it. Input (clicks with
// the headed cursor glide, keys, ticks, wheel scrolling) goes through the
// screen's own update, so it is played exactly as a player would; positions
// come from the shared Screen_Frame. Reading the screen (its formula as text,
// step, moves, animation) dispatches on Bot_Screen, so the flows in bot.odin
// are written once for both screens and only the engines' oracles differ
// (algebra_bot.odin, logic_bot.odin).
// ============================================================================

import "../algebra"
import "../core"
import "../features"
import "../logic"
import "../shared"
import "core:fmt"
import "core:strings"

// Wheel notches bot_reveal_card tries, and frames shown after each.
BOT_REVEAL_NOTCHES :: 32
BOT_REVEAL_FRAMES :: 4
// Longest animation bot_settle waits for: 30 s of frames.
BOT_SETTLE_FRAMES :: 60 * 30

// The frame of either screen: tree, nodes, scroll, clock, pause.
@(private)
bot_frame :: proc(screen: Bot_Screen) -> ^features.Screen_Frame {
	switch s in screen {
	case ^features.Gameplay_State: return &s.frame
	case ^features.Logic_Gameplay_State: return &s.frame
	}
	return nil
}

// Sends `events` to the screen's own update.
@(private)
bot_update :: proc(screen: Bot_Screen, events: []core.Event) -> core.Navigation {
	switch s in screen {
	case ^features.Gameplay_State: return features.update_gameplay(s, events)
	case ^features.Logic_Gameplay_State: return features.update_logic_gameplay(s, events)
	}
	return nil
}

// Draws the screen into `frame` (a capture renderer's glyphs, design units).
@(private)
bot_draw :: proc(screen: Bot_Screen, ctx: features.Context, frame: ^Frame) {
	frame.count = 0
	frame.used = 0
	frame.scale = max(ctx.viewport.scale, features.SCREEN_MIN_SCALE)
	previous := context.user_ptr
	context.user_ptr = rawptr(frame)
	defer context.user_ptr = previous
	switch s in screen {
	case ^features.Gameplay_State: features.draw_gameplay(s, ctx)
	case ^features.Logic_Gameplay_State: features.draw_logic_gameplay(s, ctx)
	}
}

// The center of `node`, in real pixels (what a Mouse_Input carries).
@(private)
bot_center :: proc(screen: Bot_Screen, node: int) -> shared.Vec2 {
	f := bot_frame(screen)
	r := f.tree.nodes[node].rect
	return shared.Vec2{r.x + r.w / 2, r.y + r.h / 2} * f.viewport.scale
}

// Presses and releases the mouse over `node`. Headed, the cursor glides there
// first (hovering what it passes) and holds the press for a few frames.
@(private)
bot_click :: proc(screen: Bot_Screen, node: int) -> core.Navigation {
	p := bot_center(screen, node)
	if bot_watching() {
		status := &g_watcher.status
		from := status.pointer
		for i in 1 ..= BOT_GLIDE_FRAMES {
			t := f32(i) / BOT_GLIDE_FRAMES
			status.pointer = from + (p - from) * (t * t * (3 - 2 * t))
			_ = bot_update(screen, {shared.Mouse_Input{position = status.pointer}})
			bot_show_screen(screen)
		}
		status.pointer_down = true
		_ = bot_update(screen, {shared.Mouse_Input{position = p, pressed = true, down = true}})
		for _ in 0 ..< BOT_PRESS_FRAMES {
			_ = bot_update(screen, {shared.Mouse_Input{position = p, down = true}})
			bot_show_screen(screen)
		}
		status.pointer_down = false
		navigation := bot_update(screen, {shared.Mouse_Input{position = p, released = true}})
		bot_show_screen(screen)
		return navigation
	}
	_ = bot_update(screen, {shared.Mouse_Input{position = p, pressed = true}})
	return bot_update(screen, {shared.Mouse_Input{position = p, released = true}})
}

// Presses `key`.
@(private)
bot_key :: proc(screen: Bot_Screen, key: shared.Nav_Key) {
	_ = bot_update(screen, {shared.Key_Input{key}})
	bot_show_screen(screen)
}

// Advances the screen by `dt` seconds.
@(private)
bot_tick :: proc(screen: Bot_Screen, dt: f32) {
	_ = bot_update(screen, {shared.Tick_Input{dt = dt}})
	bot_show_screen(screen)
}

// Scrolls the moves panel with the wheel until move card `index` is in view,
// as a player would; false if it never gets there.
@(private)
bot_reveal_card :: proc(screen: Bot_Screen, index: int) -> bool {
	f := bot_frame(screen)
	view := features.gp_moves_view_rect(f.origin_x)
	for _ in 0 ..< BOT_REVEAL_NOTCHES {
		r := f.tree.nodes[f.move_nodes[index]].rect
		center := shared.Vec2{r.x + r.w / 2, r.y + r.h / 2}
		if shared.contains_point(view, center) { return true }
		wheel: f32 = center.y > view.y + view.h ? -1 : 1
		over := shared.Vec2{view.x + view.w / 2, view.y + view.h / 2} * f.viewport.scale
		_ = bot_update(screen, {shared.Mouse_Input{position = over, wheel = wheel}})
		if bot_watching() { g_watcher.status.pointer = over }
		for _ in 0 ..< BOT_REVEAL_FRAMES { bot_show_screen(screen) }
	}
	return false
}

// Whether a formula animation (move, undo or restart) is playing.
@(private)
bot_animating :: proc(screen: Bot_Screen) -> bool {
	switch s in screen {
	case ^features.Gameplay_State: return s.formula_animation.duration > 0
	case ^features.Logic_Gameplay_State: return s.animation.kind != .None
	}
	return false
}

// The playing animation's clock and length, in seconds; 0, 0 when none plays.
@(private)
bot_animation_clock :: proc(screen: Bot_Screen) -> (elapsed, duration: f32) {
	if !bot_animating(screen) { return }
	switch s in screen {
	case ^features.Gameplay_State: return s.formula_animation.elapsed, s.formula_animation.duration
	case ^features.Logic_Gameplay_State: return s.animation.elapsed, s.animation.duration
	}
	return
}

// Plays the current animation to its end; false if it never ends.
@(private)
bot_settle :: proc(screen: Bot_Screen) -> bool {
	for _ in 0 ..< BOT_SETTLE_FRAMES {
		if !bot_animating(screen) { return true }
		bot_tick(screen, BOT_FRAME)
	}
	return false
}

// A heap copy of the screen, for probing; give it back with bot_release.
@(private)
bot_clone :: proc(screen: Bot_Screen) -> Bot_Screen {
	switch s in screen {
	case ^features.Gameplay_State: return new_clone(s^)
	case ^features.Logic_Gameplay_State: return new_clone(s^)
	}
	return nil
}

// Frees a copy from bot_clone. The headed watcher re-shows the last state it
// was shown when a rule breaks, so it is never left pointing at a freed copy.
@(private)
bot_release :: proc(screen: Bot_Screen) {
	if g_last_shown == screen { g_last_shown = nil }
	switch s in screen {
	case ^features.Gameplay_State: free(s)
	case ^features.Logic_Gameplay_State: free(s)
	}
}

// Copies `from` into `to`, both the same screen kind (a probe that played
// on becomes the state the bot carries forward).
@(private)
bot_adopt :: proc(to, from: Bot_Screen) {
	switch s in to {
	case ^features.Gameplay_State: s^ = from.(^features.Gameplay_State)^
	case ^features.Logic_Gameplay_State: s^ = from.(^features.Logic_Gameplay_State)^
	}
}

// The current formula as the screen's engine prints it.
@(private)
bot_current_text :: proc(screen: Bot_Screen) -> string {
	switch s in screen {
	case ^features.Gameplay_State: return bot_text(features.workspace_current(&s.workspace))
	case ^features.Logic_Gameplay_State:
		return logic_text(features.logic_workspace_current(&s.workspace))
	}
	return ""
}

// Moves applied so far.
@(private)
bot_step :: proc(screen: Bot_Screen) -> int {
	switch s in screen {
	case ^features.Gameplay_State: return features.workspace_step(&s.workspace)
	case ^features.Logic_Gameplay_State: return features.logic_workspace_step(&s.workspace)
	}
	return 0
}

// Whether the puzzle is solved.
@(private)
bot_solved :: proc(screen: Bot_Screen) -> bool {
	switch s in screen {
	case ^features.Gameplay_State: return features.workspace_solved(&s.workspace)
	case ^features.Logic_Gameplay_State: return features.logic_workspace_solved(&s.workspace)
	}
	return false
}

// Moves listed now, and the one under the cursor (-1 when none).
@(private)
bot_moves :: proc(screen: Bot_Screen) -> (count, selected: int) {
	switch s in screen {
	case ^features.Gameplay_State: return s.workspace.moves.count, s.workspace.selected_move
	case ^features.Logic_Gameplay_State: return s.workspace.moves.count, s.workspace.selected_move
	}
	return 0, -1
}

// The text of move `index` of the list, as the seen-set keys it: "formula|move".
@(private)
bot_move_key :: proc(screen: Bot_Screen, index: int) -> string {
	switch s in screen {
	case ^features.Gameplay_State:
		return bot_key_of(bot_current_text(screen), s.workspace.moves.items[index])
	case ^features.Logic_Gameplay_State:
		return bot_key_of(bot_current_text(screen), s.workspace.moves.items[index])
	}
	return ""
}

// How the bot keys a move from a formula: "formula|move".
@(private)
bot_key_of :: proc(source: string, move: any) -> string {
	return fmt.tprintf("%s|%v", source, move)
}

// The player-facing name of move `index` ("Distribute 3", "De Morgan's law").
@(private)
bot_move_name :: proc(screen: Bot_Screen, index: int) -> string {
	switch s in screen {
	case ^features.Gameplay_State:
		current := features.workspace_current(&s.workspace)
		view := algebra.describe_move(current, s.workspace.moves.items[index])
		return strings.clone(algebra.label_str(&view.action), context.temp_allocator)
	case ^features.Logic_Gameplay_State:
		current := features.logic_workspace_current(&s.workspace)
		return logic.describe_move(current, s.workspace.moves.items[index]).name
	}
	return ""
}

// The formula tiles a player can click.
@(private)
bot_tile_count :: proc(screen: Bot_Screen) -> int {
	switch s in screen {
	case ^features.Gameplay_State: return s.tile_node_count
	case ^features.Logic_Gameplay_State: return s.tile_node_count
	}
	return 0
}

// Whether Apply has what it needs: the Transformation screen needs a selected
// term or operator; LOGIC always has a selection.
@(private)
bot_has_scope :: proc(screen: Bot_Screen) -> bool {
	switch s in screen {
	case ^features.Gameplay_State: return features.workspace_has_scope(&s.workspace)
	case ^features.Logic_Gameplay_State: return true
	}
	return false
}

// The last history entry's title and note.
@(private)
bot_last_entry :: proc(screen: Bot_Screen) -> (title, note: string) {
	switch s in screen {
	case ^features.Gameplay_State:
		w := &s.workspace
		if w.entry_count == 0 { return }
		e := &w.entries[w.entry_count - 1]
		return strings.clone(
			algebra.label_str(&e.title),
			context.temp_allocator,
		), strings.clone(algebra.label_str(&e.note), context.temp_allocator)
	case ^features.Logic_Gameplay_State:
		w := &s.workspace
		if w.entry_count == 0 { return }
		e := w.entries[w.entry_count - 1]
		return e.title, e.note
	}
	return
}

// The animation's direction and banner: forward for a move, rewinding for an
// undo; the caption names the move (the Transformation screen captions only
// rewinds, so a forward caption is "").
@(private)
bot_animation_view :: proc(screen: Bot_Screen) -> (rewinding: bool, caption: string) {
	if !bot_animating(screen) { return }
	switch s in screen {
	case ^features.Gameplay_State:
		a := &s.formula_animation
		if a.playback != .Rewind { return false, "" }
		return true, strings.clone(algebra.label_str(&a.caption), context.temp_allocator)
	case ^features.Logic_Gameplay_State:
		return s.animation.playback == .Rewind, s.animation.caption
	}
	return
}

// The node of formula tile `index`.
@(private)
bot_tile_node :: proc(screen: Bot_Screen, index: int) -> int {
	switch s in screen {
	case ^features.Gameplay_State: return s.tile_nodes[index]
	case ^features.Logic_Gameplay_State: return s.tile_nodes[index]
	}
	return -1
}

// The solver's next move, as bot_move_key keys it, with its name. The
// Transformation screen's hint also names the tile that lists it; LOGIC's
// names none (tile = -1).
@(private)
bot_hint :: proc(screen: Bot_Screen) -> (key, name: string, tile: int, ok: bool) {
	text := bot_current_text(screen)
	switch s in screen {
	case ^features.Gameplay_State:
		move: algebra.Move
		move, tile, ok = features.workspace_hint(&s.workspace)
		if !ok { return }
		view := algebra.describe_move(features.workspace_current(&s.workspace), move)
		name = strings.clone(algebra.label_str(&view.action), context.temp_allocator)
		return bot_key_of(text, move), name, tile, true
	case ^features.Logic_Gameplay_State:
		move: logic.Move
		move, ok = features.logic_workspace_hint(&s.workspace)
		if !ok { return }
		name = logic.describe_move(features.logic_workspace_current(&s.workspace), move).name
		return bot_key_of(text, move), name, -1, true
	}
	return
}
