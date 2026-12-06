package game_module

import "../core"
import "../features"
import "../hot_reload"
import "core:testing"

// Drives the module through api(), the table a release build links in and a
// debug build reaches through the exported symbol: no library, no window.
//
// One test only: the module keeps its host in a package global (g_host), so
// tests here would race if the runner spread them over threads.

@(private = "file")
Fake_Host :: struct {
	textures_drawn:  int,
	cursor_hidden:   bool,
	next_texture_id: u32,
}

@(private = "file")
fake :: proc "contextless" (user_data: rawptr) -> ^Fake_Host { return (^Fake_Host)(user_data) }

@(private = "file")
fake_host_api :: proc(host: ^Fake_Host) -> hot_reload.Host_API {
	return {
		abi_version = hot_reload.ABI_VERSION,
		struct_size = u32(size_of(hot_reload.Host_API)),
		user_data = host,
		log = proc "c" (_: rawptr, _: u32, _: cstring) {  },
		load_texture = proc "c" (user_data: rawptr, _: cstring) -> u32 {
			h := fake(user_data)
			h.next_texture_id += 1
			return h.next_texture_id
		},
		load_font = proc "c" (_: rawptr, _: cstring, _: i32) -> u32 { return 1 },
		measure_text = proc "c" (_: rawptr, text: cstring, size: i32, _: u32) -> f32 {
			return f32(len(text)) * f32(size) * 0.5
		},
		draw_text = proc "c" (
			_: rawptr,
			_: cstring,
			_, _: f32,
			_: i32,
			_, _, _, _: u8,
			_: u32,
		) {  },
		fill_rect = proc "c" (_: rawptr, _, _, _, _: f32, _, _, _, _: u8) {  },
		outline_rect = proc "c" (_: rawptr, _, _, _, _, _: f32, _, _, _, _: u8) {  },
		draw_texture = proc "c" (user_data: rawptr, _: u32, _, _, _, _: f32, _, _, _, _: u8) {
			fake(user_data).textures_drawn += 1
		},
		begin_clip = proc "c" (_: rawptr, _, _, _, _: f32) {  },
		end_clip = proc "c" (_: rawptr) {  },
		set_cursor_visible = proc "c" (user_data: rawptr, visible: u32) {
			fake(user_data).cursor_hidden = visible == 0
		},
	}
}

@(private = "file")
send :: proc(api: ^hot_reload.Game_Module_API, state: rawptr, events: ..hot_reload.Hot_Event) {
	api.update(state, raw_data(events), u64(len(events)))
}

@(private = "file")
key :: proc(k: u32) -> hot_reload.Hot_Event {
	return {kind = hot_reload.EVENT_KEY_INPUT, key = k}
}

@(test)
given_the_linked_in_module_when_played_through_its_api_then_it_starts_draws_picks_a_cursor_and_restores :: proc(
	t: ^testing.T,
) {
	host: Fake_Host
	host_api := fake_host_api(&host)
	api := api()

	// Given: the module's API table, as a release build gets it.
	testing.expect_value(t, api.abi_version, u32(hot_reload.ABI_VERSION))

	// When: it starts with no snapshot.
	raw := api.initialize(&host_api, 1440, 900, {})
	testing.expect(t, raw != nil, "the module starts")
	if raw == nil { return }
	state := (^Game_State)(raw)

	// Then: it opens on the menu with the quill, and hides the OS cursor.
	_, on_menu := state.screen.(features.Menu_State)
	testing.expect(t, on_menu, "a fresh start opens the main menu")
	testing.expect_value(t, state.cursor.style, core.Cursor_Style.Quill)
	testing.expect(t, host.cursor_hidden, "the sprite replaces the OS cursor")

	// When: a frame is ticked and drawn.
	send(api, raw, {kind = hot_reload.EVENT_TICK_INPUT, dt = 1.0 / 60})
	api.draw(raw)
	// Then: the menu background and the cursor sprite are drawn.
	testing.expect(t, host.textures_drawn >= 2, "menu background and cursor are drawn")

	// When: the player opens Settings (third menu button) and picks the next
	// style after the quill.
	send(api, raw, key(hot_reload.KEY_DOWN), key(hot_reload.KEY_DOWN), key(hot_reload.KEY_CONFIRM))
	_, on_settings := state.screen.(features.Settings_State)
	testing.expect(t, on_settings, "Down, Down, Confirm opens Settings")
	send(api, raw, key(hot_reload.KEY_RIGHT), key(hot_reload.KEY_CONFIRM))
	// Then: the pointer and the config both change at once.
	testing.expect_value(t, state.cursor.style, core.Cursor_Style.Rune_Arrow)
	testing.expect_value(t, state.ctx.config.cursor, core.Cursor_Style.Rune_Arrow)

	// When: F2 cycles the cursor while Settings is open.
	send(api, raw, key(hot_reload.KEY_NEXT_CURSOR))
	// Then: the picker follows, so the next update does not undo F2.
	send(api, raw, {kind = hot_reload.EVENT_TICK_INPUT, dt = 1.0 / 60})
	testing.expect_value(t, state.cursor.style, core.Cursor_Style.System)
	if s, ok := state.screen.(features.Settings_State); ok {
		testing.expect_value(t, s.cursor, core.Cursor_Style.System)
	}
	testing.expect(t, !host.cursor_hidden, "System shows the OS cursor again")

	// When: Down from the rune arrow (fourth column) reaches the variable
	// themes, and Confirm picks the fourth one.
	send(api, raw, key(hot_reload.KEY_DOWN), key(hot_reload.KEY_CONFIRM))
	// Then: the config takes the theme at once, for the next puzzle opened.
	testing.expect_value(t, state.ctx.config.variables, core.Variable_Theme.Scrolls)

	// When: the state is snapshotted and a new instance starts from it.
	size: u64
	testing.expect_value(t, api.snapshot(raw, {}, &size), u32(1))
	bytes := make([]u8, int(size), context.temp_allocator)
	written: u64
	testing.expect_value(
		t,
		api.snapshot(raw, {data = raw_data(bytes), len = size}, &written),
		u32(1),
	)
	api.shutdown(raw)
	restored := api.initialize(&host_api, 1440, 900, {data = raw_data(bytes), len = written})
	testing.expect(t, restored != nil, "the module restores from its snapshot")
	if restored == nil { return }
	defer api.shutdown(restored)
	// Then: the screen, cursor and variable theme come back.
	again := (^Game_State)(restored)
	_, back_on_settings := again.screen.(features.Settings_State)
	testing.expect(t, back_on_settings, "the snapshot keeps the Settings screen")
	testing.expect_value(t, again.cursor.style, core.Cursor_Style.System)
	testing.expect_value(t, again.ctx.config.variables, core.Variable_Theme.Scrolls)
	if s, ok := again.screen.(features.Settings_State); ok {
		testing.expect_value(t, s.variables, core.Variable_Theme.Scrolls)
	}

	// And: a snapshot from before themes (12 bytes) restores with Classic.
	old := bytes[:12]
	from_old := api.initialize(&host_api, 1440, 900, {data = raw_data(old), len = 12})
	if from_old != nil {
		defer api.shutdown(from_old)
		testing.expect_value(
			t,
			(^Game_State)(from_old).ctx.config.variables,
			core.Variable_Theme.Classic,
		)
	}
}
