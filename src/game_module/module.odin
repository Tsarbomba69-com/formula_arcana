package game_module

import "../core"
import "../features"
import "../hot_reload"
import "../shared"
import "base:runtime"
import "core:log"
import "core:strings"

MODULE_STATE_VERSION :: 1

Game_State :: struct {
	ctx:    features.Context,
	screen: features.Screen_State,
	cursor: features.Cursor_State,
}

// Snapshot layout (u32 words): state version, screen category, then (since
// the cursor was added; older snapshots stop at 8 bytes) the cursor style,
// then (since variable themes; older ones stop at 12) the variable theme.
SNAPSHOT_SIZE :: 16

@(private = "file")
g_host: ^hot_reload.Host_API
g_api: hot_reload.Game_Module_API

module_log_proc :: proc(
	data: rawptr,
	level: log.Level,
	text: string,
	options: log.Options,
	location := #caller_location,
) {
	if g_host == nil || g_host.log == nil { return }
	cstr, err := strings.clone_to_cstring(text, context.temp_allocator)
	if err != nil { return }
	g_host.log(g_host.user_data, u32(level), cstr)
}

module_context :: proc() -> runtime.Context {
	c := runtime.default_context()
	c.logger = log.Logger {
		procedure    = module_log_proc,
		lowest_level = .Debug,
	}
	return c
}

host_load_texture :: proc(path: cstring) -> (shared.Texture_Id, bool) {
	id := g_host.load_texture(g_host.user_data, path)
	return shared.Texture_Id(id), id != 0
}

host_load_font :: proc(path: cstring, size: i32) -> (shared.Font_Id, bool) {
	id := g_host.load_font(g_host.user_data, path, size)
	return shared.Font_Id(id), id != 0
}

module_measure_text :: proc(
	text: string,
	size: i32,
	font_id: shared.Font_Id = shared.INVALID_FONT_ID,
) -> f32 {
	cstr := strings.clone_to_cstring(text, context.temp_allocator)
	return g_host.measure_text(g_host.user_data, cstr, size, u32(font_id))
}

module_draw_text :: proc(
	text: string,
	pos: shared.Vec2,
	size: i32,
	color: shared.Color,
	font_id: shared.Font_Id = shared.INVALID_FONT_ID,
) {
	cstr := strings.clone_to_cstring(text, context.temp_allocator)
	g_host.draw_text(
		g_host.user_data,
		cstr,
		pos.x,
		pos.y,
		size,
		color[0],
		color[1],
		color[2],
		color[3],
		u32(font_id),
	)
}

module_fill_rect :: proc(rect: shared.Rect, color: shared.Color) {
	g_host.fill_rect(
		g_host.user_data,
		rect.x,
		rect.y,
		rect.w,
		rect.h,
		color[0],
		color[1],
		color[2],
		color[3],
	)
}

module_outline_rect :: proc(rect: shared.Rect, thickness: f32, color: shared.Color) {
	g_host.outline_rect(
		g_host.user_data,
		rect.x,
		rect.y,
		rect.w,
		rect.h,
		thickness,
		color[0],
		color[1],
		color[2],
		color[3],
	)
}

module_draw_texture :: proc(id: shared.Texture_Id, rect: shared.Rect, tint: shared.Color) {
	g_host.draw_texture(
		g_host.user_data,
		u32(id),
		rect.x,
		rect.y,
		rect.w,
		rect.h,
		tint[0],
		tint[1],
		tint[2],
		tint[3],
	)
}

module_show_system_cursor :: proc(visible: bool) {
	g_host.set_cursor_visible(g_host.user_data, visible ? 1 : 0)
}

module_begin_clip :: proc(rect: shared.Rect) {
	g_host.begin_clip(g_host.user_data, rect.x, rect.y, rect.w, rect.h)
}

module_end_clip :: proc() {
	g_host.end_clip(g_host.user_data)
}

module_begin_layer :: proc(area: shared.Rect) -> bool {
	return g_host.begin_layer(g_host.user_data, area.x, area.y, area.w, area.h) != 0
}

module_end_layer :: proc() {
	g_host.end_layer(g_host.user_data)
}

module_draw_melt :: proc(area: shared.Rect, params: shared.Melt_Params) {
	g_host.draw_melt(
		g_host.user_data,
		area.x,
		area.y,
		area.w,
		area.h,
		params.melt,
		params.seed,
		params.time,
		params.tile_h,
	)
}

noop_begin :: proc() {  }
noop_end :: proc() {  }
noop_clear :: proc(color: shared.Color) {  }

module_renderer :: proc() -> (r: shared.Renderer) {
	r = {
		begin_frame  = noop_begin,
		end_frame    = noop_end,
		clear        = noop_clear,
		measure_text = module_measure_text,
		draw_text    = module_draw_text,
		fill_rect    = module_fill_rect,
		outline_rect = module_outline_rect,
		draw_texture = module_draw_texture,
		begin_clip   = module_begin_clip,
		end_clip     = module_end_clip,
	}
	// Optional v3 effects: an older host leaves them nil and features fall back.
	if hot_reload.host_api_has_layers(g_host) {
		r.begin_layer = module_begin_layer
		r.end_layer = module_end_layer
		r.draw_melt = module_draw_melt
	}
	return
}

@(private)
game_initialize :: proc "c" (
	host: ^hot_reload.Host_API,
	width, height: i32,
	snapshot: hot_reload.Byte_Buffer,
) -> rawptr {
	context = module_context()
	if !hot_reload.host_api_is_compatible(host) { return nil }
	g_host = host
	state := new(Game_State)
	state.ctx = {
		config       = core.default_config(),
		viewport     = shared.viewport_of(width, height),
		renderer     = module_renderer(),
		load_texture = host_load_texture,
		load_font    = host_load_font,
	}
	// Optional v3 callback: an older host keeps its own cursor.
	if hot_reload.host_api_has_cursor(host) {
		state.ctx.show_system_cursor = module_show_system_cursor
	}
	navigation: core.Navigation = core.Go_Main_Menu{}
	if snapshot.data != nil && snapshot.len >= 8 {
		words := ([^]u32)(snapshot.data)
		if words[0] == MODULE_STATE_VERSION {
			switch words[1] {
			case 1: navigation = core.Go_Level_Select {
						difficulty = .Normal,
					}
			case 2: navigation = core.Go_Archives{}
			case 3: navigation = core.Go_Settings {
						tab = .Audio,
					}
			case 4: navigation = core.Go_Gameplay{}
			}
			if snapshot.len >= 12 && words[2] < len(core.Cursor_Style) {
				state.ctx.config.cursor = core.Cursor_Style(words[2])
			}
			if snapshot.len >= 16 && words[3] < len(core.Variable_Theme) {
				state.ctx.config.variables = core.Variable_Theme(words[3])
			}
		}
	}
	state.cursor = features.init_cursor(&state.ctx, state.ctx.config.cursor)
	state.screen = features.enter(navigation, &state.ctx)
	return rawptr(state)
}

@(private)
game_update :: proc "c" (raw_state: rawptr, events: ^hot_reload.Hot_Event, count: u64) {
	context = module_context()
	if raw_state == nil { return }
	state := (^Game_State)(raw_state)
	event_array := ([^]hot_reload.Hot_Event)(events)
	for i in 0 ..< int(count) {
		event := event_array[i]
		switch event.kind {
		case hot_reload.EVENT_WINDOW_RESIZED:
			state.ctx.viewport = shared.viewport_of(event.width, event.height)
			features.resize_screen(&state.screen, &state.ctx)
		case hot_reload.EVENT_MOUSE_INPUT:
			mouse := shared.Mouse_Input {
				position   = {event.x, event.y},
				pressed    = event.flags & hot_reload.EVENT_FLAG_PRESSED != 0,
				released   = event.flags & hot_reload.EVENT_FLAG_RELEASED != 0,
				down       = event.flags & hot_reload.EVENT_FLAG_DOWN != 0,
				wheel      = event.wheel,
				off_screen = event.flags & hot_reload.EVENT_FLAG_OFF_SCREEN != 0,
			}
			features.track_cursor(&state.cursor, mouse)
			core_events := []core.Event{mouse}
			dispatch(state, core_events)
		case hot_reload.EVENT_KEY_INPUT:
			if event.key == hot_reload.KEY_NEXT_CURSOR {
				features.cycle_cursor(&state.cursor, &state.ctx)
				state.ctx.config.cursor = state.cursor.style
				features.settings_set_cursor(&state.screen, state.cursor.style)
				continue
			}
			key: shared.Nav_Key
			switch event.key {
			case hot_reload.KEY_UP: key = .Up
			case hot_reload.KEY_DOWN: key = .Down
			case hot_reload.KEY_LEFT: key = .Left
			case hot_reload.KEY_RIGHT: key = .Right
			case hot_reload.KEY_CONFIRM: key = .Confirm
			case hot_reload.KEY_BACK: key = .Back
			case hot_reload.KEY_UNDO: key = .Undo
			case hot_reload.KEY_PAUSE: key = .Pause
			case: continue // a key this module doesn't know
			}
			core_events := []core.Event{shared.Key_Input{key}}
			dispatch(state, core_events)
		case hot_reload.EVENT_TICK_INPUT:
			features.tick_cursor(&state.cursor, event.dt)
			core_events := []core.Event{shared.Tick_Input{event.dt}}
			dispatch(state, core_events)
		}

	}
}

// Hands the events to the active screen, applies a cursor or variable theme
// picked in Settings, then follows any navigation the screen asked for.
@(private)
dispatch :: proc(state: ^Game_State, events: []core.Event) {
	navigation := features.update_screen(&state.screen, events)
	if style, ok := features.settings_cursor(&state.screen); ok && style != state.cursor.style {
		features.set_cursor_style(&state.cursor, &state.ctx, style)
		state.ctx.config.cursor = style
	}
	if theme, ok := features.settings_variables(&state.screen); ok {
		state.ctx.config.variables = theme
	}
	if navigation != nil {
		state.screen = features.enter(navigation, &state.ctx)
	}
}

@(private)
game_draw :: proc "c" (raw_state: rawptr) {
	context = module_context()
	if raw_state == nil { return }
	state := (^Game_State)(raw_state)
	features.draw_screen(&state.screen, state.ctx)
	features.draw_cursor(&state.cursor, &state.ctx)
}

@(private)
game_snapshot :: proc "c" (
	raw_state: rawptr,
	destination: hot_reload.Byte_Buffer,
	bytes_written: ^u64,
) -> u32 {
	if raw_state == nil || bytes_written == nil { return 0 }
	bytes_written^ = SNAPSHOT_SIZE
	if destination.data == nil && destination.len == 0 { return 1 }
	if destination.data == nil || destination.len < SNAPSHOT_SIZE { return 0 }
	state := (^Game_State)(raw_state)
	words := ([^]u32)(destination.data)
	words[0] = MODULE_STATE_VERSION
	switch screen in state.screen {
	case features.Menu_State: words[1] = 0
	case features.Level_Select_State: words[1] = 1
	case features.Archives_State: words[1] = 2
	case features.Settings_State: words[1] = 3
	case features.Gameplay_State: words[1] = 4
	// The snapshot keeps no puzzle index, and puzzle 0 is not a LOGIC puzzle:
	// a reload goes back to puzzle selection.
	case features.Logic_Gameplay_State: words[1] = 1
	case: words[1] = 0
	}
	words[2] = u32(state.cursor.style)
	words[3] = u32(state.ctx.config.variables)
	return 1
}

@(private)
game_shutdown :: proc "c" (raw_state: rawptr) {
	context = module_context()
	if raw_state == nil { return }
	free((^Game_State)(raw_state))
}

// The module's API table. A debug build reaches it through the exported symbol
// below, from the hot-reloaded library; a release build links this package
// into the host and calls it directly. Both then go through the same table.
api :: proc() -> ^hot_reload.Game_Module_API {
	g_api = hot_reload.Game_Module_API {
		abi_version = hot_reload.ABI_VERSION,
		struct_size = u32(size_of(hot_reload.Game_Module_API)),
		initialize  = game_initialize,
		update      = game_update,
		draw        = game_draw,
		snapshot    = game_snapshot,
		shutdown    = game_shutdown,
	}
	return &g_api
}

@(export, link_name = "game_module_api_v1")
game_module_api_v1 :: proc "c" () -> ^hot_reload.Game_Module_API {
	context = runtime.default_context()
	return api()
}
