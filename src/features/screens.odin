package features

import "../core"
import "../shared"

// Everything a screen needs from the app, passed in (never reached for).
Context :: struct {
	config:             core.Config,
	progress:           core.Progress,
	viewport:           shared.Viewport,
	renderer:           shared.Renderer,
	load_texture:       proc(_: cstring) -> (shared.Texture_Id, bool),
	load_font:          proc(_: cstring, _: i32) -> (shared.Font_Id, bool),
	// Shows or hides the OS cursor; nil when the host can't, and then the game
	// keeps the OS cursor instead of drawing its own.
	show_system_cursor: proc(visible: bool),
}

// ---- One state type per screen (stubs, to be grown) ------------------------

Level_Select_State :: struct {
	unlocked:     core.Level_Set, // from save data, not from the menu
	selected:     int,
	difficulty:   core.Difficulty,
	viewport:     shared.Viewport,
	tree:         core.UI_Tree,
	ix:           core.Interaction,
	puzzle_nodes: [len(PUZZLES)]int,
	grid:         Puzzle_Grid, // visual rows of cards, grouped by category (keyboard Up / Down)
	back_node:    int,
	font:         shared.Font_Id,
	pressed:      Maybe(int), // used only by direct, uninitialized state callers
	// Each card's goal draws its own puzzle's variables in the chosen theme.
	variables:    [len(PUZZLES)]Variable_Icons,
}

Settings_State :: struct {
	active_tab:        core.Settings_Tab,
	pending_audio:     core.Audio_Settings, // copied from the REAL config on entry
	pending_graphics:  core.Graphics_Settings,
	is_dirty:          bool,
	// The cursor applies at once: the module reads this after every update.
	cursor:            core.Cursor_Style,
	viewport:          shared.Viewport,
	tree:              core.UI_Tree,
	ix:                core.Interaction,
	cursor_nodes:      [core.Cursor_Style]int,
	previews:          [core.Cursor_Style]shared.Texture_Id,
	// The variable theme, read by the module the same way; puzzles opened
	// after the change draw it.
	variables:         core.Variable_Theme,
	variable_nodes:    [core.Variable_Theme]int,
	variable_previews: [core.Variable_Theme]shared.Texture_Id,
	font:              shared.Font_Id,
}

Archives_State :: struct {}

// The active screen OWNS its state. Changing screen == replacing this value.
// No parallel status enum, no loose nav_payload.
Screen_State :: union {
	Menu_State,
	Level_Select_State,
	Settings_State,
	Archives_State,
	Gameplay_State,
	Logic_Gameplay_State,
}

// ---- Transitions -----------------------------------------------------------

enter :: proc(nav: core.Navigation, ctx: ^Context) -> Screen_State {
	switch n in nav {
	case core.Go_Main_Menu: return init_menu(ctx)
	case core.Go_Level_Select: return init_puzzle_select(ctx, n.difficulty)
	case core.Go_Gameplay:
		if n.puzzle_index < 0 || n.puzzle_index >= len(PUZZLES) { return nil }
		puzzle := PUZZLES[n.puzzle_index]
		// A puzzle with an authored goal (LOGIC) plays on its own screen.
		if goal_is_authored(puzzle.category) {
			return init_logic_gameplay(ctx, puzzle, run_info_for(ctx.progress))
		}
		return init_gameplay(ctx, puzzle, run_info_for(ctx.progress))
	case core.Go_Archives: return Archives_State{}
	case core.Go_Settings: return init_settings(ctx, n.tab)
	case nil: return nil
	}
	return nil
}

update_screen :: proc(s: ^Screen_State, events: []core.Event) -> core.Navigation {
	switch &v in s^ {
	case Menu_State: return update_menu(&v, events)
	case Level_Select_State: return update_puzzle_select(&v, events)
	case Gameplay_State: return update_gameplay(&v, events)
	case Logic_Gameplay_State: return update_logic_gameplay(&v, events)
	case Settings_State: return update_settings(&v, events)
	case Archives_State: return back_to_menu(events)
	case nil: return nil
	}
	return nil
}

resize_screen :: proc(s: ^Screen_State, ctx: ^Context) {
	#partial switch &v in s^ {
	case Menu_State: layout_menu(&v, ctx)
	case Level_Select_State: layout_puzzle_select(&v, ctx)
	case Gameplay_State: layout_gameplay(&v, ctx)
	case Logic_Gameplay_State: layout_logic_gameplay(&v, ctx)
	case Settings_State: layout_settings(&v, ctx)
	}
}

draw_screen :: proc(s: ^Screen_State, ctx: Context) {
	switch &v in s^ {
	case Menu_State: draw_menu(&v, ctx.renderer)
	case Level_Select_State: draw_puzzle_select(&v, ctx)
	case Settings_State: draw_settings(&v, ctx)
	case Archives_State: draw_placeholder(ctx, "ARCHIVES")
	case Gameplay_State: draw_gameplay(&v, ctx)
	case Logic_Gameplay_State: draw_logic_gameplay(&v, ctx)
	case nil:
	}
}

// ---- Placeholders ----------------------------------------------------------

// Esc comes through the event stream like everything else (no rl.IsKeyPressed).
back_to_menu :: proc(events: []core.Event) -> core.Navigation {
	for ev in events {
		if k, ok := ev.(shared.Key_Input); ok && k.key == .Back {
			return core.Go_Main_Menu{}
		}
	}
	return nil
}

draw_placeholder :: proc(ctx: Context, title: string) {
	s := ctx.viewport.scale
	ctx.renderer.draw_text(title, {270 * s, 260 * s}, i32(30 * s), {120, 220, 120, 255})
}
