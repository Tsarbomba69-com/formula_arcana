package features

import "../core"
import "../shared"
import "core:os"
import "core:testing"

// Fakes record into thread-locals: tests run on several threads at once.
@(private = "file", thread_local)
g_os_cursor_calls: [dynamic]bool
@(private = "file", thread_local)
g_drawn: [dynamic]shared.Rect
@(private = "file", thread_local)
g_missing: core.Cursor_Style // this style's art "fails to load"

@(private = "file")
fake_load_texture :: proc(path: cstring) -> (shared.Texture_Id, bool) {
	for art, s in CURSORS {
		if art.path == path { return shared.Texture_Id(int(s) + 1), s != g_missing }
	}
	return shared.INVALID_TEXTURE_ID, false
}

@(private = "file")
fake_show_system_cursor :: proc(visible: bool) { append(&g_os_cursor_calls, visible) }

@(private = "file")
fake_draw_texture :: proc(id: shared.Texture_Id, dest: shared.Rect, tint: shared.Color) {
	append(&g_drawn, dest)
}

@(private = "file")
fake_draw_text :: proc(_: string, _: shared.Vec2, _: i32, _: shared.Color, _: shared.Font_Id) {  }
@(private = "file")
fake_fill_rect :: proc(_: shared.Rect, _: shared.Color) {  }
@(private = "file")
fake_outline_rect :: proc(_: shared.Rect, _: f32, _: shared.Color) {  }

@(private = "file")
cursor_test_context :: proc(can_hide_os_cursor := true) -> Context {
	g_os_cursor_calls = make([dynamic]bool, context.temp_allocator)
	g_drawn = make([dynamic]shared.Rect, context.temp_allocator)
	g_missing = .System // System has no art, so nothing is missing
	ctx := Context {
		viewport = shared.viewport_of(1440, 900), // scale 1: design units are pixels
		renderer = {
			measure_text = fake_measure,
			draw_text = fake_draw_text,
			fill_rect = fake_fill_rect,
			outline_rect = fake_outline_rect,
			draw_texture = fake_draw_texture,
		},
		load_texture = fake_load_texture,
	}
	if can_hide_os_cursor { ctx.show_system_cursor = fake_show_system_cursor }
	return ctx
}

@(private = "file")
move_pointer :: proc(c: ^Cursor_State, at: shared.Vec2, down := false, off_screen := false) {
	track_cursor(c, {position = at, down = down, off_screen = off_screen})
}

// ============================================================================
// Feature: the cursor catalog
//   Rule: every style but System has art on disk, a hotspot inside the image
//         and a positive size, so F2 never lands on a broken entry.
// ============================================================================

@(test)
given_the_cursor_catalog_when_checked_then_every_styled_entry_has_art_a_hotspot_and_a_size :: proc(
	t: ^testing.T,
) {
	for art, style in CURSORS {
		testing.expect(t, art.label != "", "every style has a label")
		if style == .System {
			testing.expect(t, art.path == nil, "System means the OS cursor: no art")
			continue
		}
		// CURSORS paths are relative to the repository root (the game's working
		// folder). Resolve them from this file, not from wherever the tests run.
		on_disk, _ := os.join_path(
			{#directory, "..", "..", string(art.path)},
			context.temp_allocator,
		)
		testing.expectf(t, os.exists(on_disk), "%v: %s exists", style, on_disk)
		testing.expectf(
			t,
			art.hotspot.x >= 0 && art.hotspot.x <= 1,
			"%v: hotspot x in 0..1",
			style,
		)
		testing.expectf(
			t,
			art.hotspot.y >= 0 && art.hotspot.y <= 1,
			"%v: hotspot y in 0..1",
			style,
		)
		testing.expectf(t, art.size > 0, "%v: positive size", style)
	}
}

// ============================================================================
// Feature: drawing the themed cursor
//   Rule: the sprite replaces the OS cursor only when its art loaded and the
//         host can hide the OS cursor; its hotspot sits on the pointer.
// ============================================================================

@(test)
given_a_styled_cursor_when_drawn_then_the_os_cursor_hides_and_the_hotspot_sits_on_the_pointer :: proc(
	t: ^testing.T,
) {
	// Given: the crystal style, and a host that can hide its cursor.
	ctx := cursor_test_context()
	c := init_cursor(&ctx, .Crystal)
	move_pointer(&c, {300, 200})

	// When: the cursor is drawn.
	draw_cursor(&c, &ctx)

	// Then: the OS cursor was hidden once, and the sprite's hotspot is the pointer.
	testing.expect_value(t, len(g_os_cursor_calls), 1)
	testing.expect_value(t, g_os_cursor_calls[0], false)
	testing.expect_value(t, len(g_drawn), 1)
	art := CURSORS[.Crystal]
	r := g_drawn[0]
	testing.expect_value(t, r.w, art.size)
	testing.expect_value(t, r.x + art.hotspot.x * r.w, f32(300))
	testing.expect_value(t, r.y + art.hotspot.y * r.h, f32(200))
}

@(test)
given_a_style_whose_art_failed_to_load_when_drawn_then_the_os_cursor_stays :: proc(t: ^testing.T) {
	ctx := cursor_test_context()
	g_missing = .Staff
	c := init_cursor(&ctx, .Staff)
	move_pointer(&c, {300, 200})
	draw_cursor(&c, &ctx)

	testing.expect_value(t, len(g_os_cursor_calls), 1)
	testing.expect_value(t, g_os_cursor_calls[0], true)
	testing.expect_value(t, len(g_drawn), 0)
}

@(test)
given_a_host_that_cannot_hide_its_cursor_when_drawn_then_no_sprite_is_drawn :: proc(
	t: ^testing.T,
) {
	ctx := cursor_test_context(can_hide_os_cursor = false)
	c := init_cursor(&ctx, .Crystal)
	move_pointer(&c, {300, 200})
	draw_cursor(&c, &ctx)

	testing.expect_value(t, len(g_drawn), 0) // two cursors would show otherwise
}

@(test)
given_the_pointer_left_the_window_when_drawn_then_no_sprite_is_drawn :: proc(t: ^testing.T) {
	ctx := cursor_test_context()
	c := init_cursor(&ctx, .Crystal)
	move_pointer(&c, {0, 200}, off_screen = true)
	draw_cursor(&c, &ctx)

	testing.expect_value(t, len(g_drawn), 0)
}

@(test)
given_the_button_is_held_when_drawn_then_the_sprite_shrinks_around_the_hotspot :: proc(
	t: ^testing.T,
) {
	// Given: the button is held long enough for the press to settle.
	ctx := cursor_test_context()
	c := init_cursor(&ctx, .Quill)
	move_pointer(&c, {640, 360}, down = true)
	for _ in 0 ..< 60 { tick_cursor(&c, 1.0 / 60) }

	// When: drawn.
	draw_cursor(&c, &ctx)

	// Then: smaller than at rest, with the click point unmoved.
	art := CURSORS[.Quill]
	r := g_drawn[0]
	testing.expect(t, abs(r.w - art.size * CURSOR_PRESS_SCALE) < 0.01, "pressed size")
	testing.expect(t, abs(r.x + art.hotspot.x * r.w - 640) < 0.01, "hotspot x unmoved")
	testing.expect(t, abs(r.y + art.hotspot.y * r.h - 360) < 0.01, "hotspot y unmoved")
}

// ============================================================================
// Feature: trying every style with F2
//   Rule: F2 steps through every style in order, wrapping, names the new one,
//         and the OS cursor shows exactly while System is chosen.
// ============================================================================

@(test)
given_any_style_when_f2_is_pressed_through_the_list_then_every_style_comes_up_and_it_wraps :: proc(
	t: ^testing.T,
) {
	ctx := cursor_test_context()
	c := init_cursor(&ctx, .Crystal)
	seen: [core.Cursor_Style]bool
	for _ in 0 ..< len(core.Cursor_Style) {
		cycle_cursor(&c, &ctx)
		seen[c.style] = true
		testing.expect(t, c.label_time > 0, "the new style's name shows")
		visible := g_os_cursor_calls[len(g_os_cursor_calls) - 1]
		testing.expect_value(t, visible, c.style == .System)
	}
	testing.expect_value(t, c.style, core.Cursor_Style.Crystal)
	for was_seen, style in seen { testing.expectf(t, was_seen, "%v came up", style) }
}

@(test)
given_the_label_shows_when_time_passes_then_it_goes_away :: proc(t: ^testing.T) {
	ctx := cursor_test_context()
	c := init_cursor(&ctx, .Crystal)
	cycle_cursor(&c, &ctx)
	tick_cursor(&c, CURSOR_LABEL_SECONDS + 0.1)
	testing.expect_value(t, c.label_time, f32(0))
}

@(test)
given_the_os_cursor_state_is_unchanged_when_synced_again_then_the_host_is_not_called :: proc(
	t: ^testing.T,
) {
	ctx := cursor_test_context()
	c := init_cursor(&ctx, .Crystal)
	sync_system_cursor(&c, &ctx)
	sync_system_cursor(&c, &ctx)
	testing.expect_value(t, len(g_os_cursor_calls), 1)
}
