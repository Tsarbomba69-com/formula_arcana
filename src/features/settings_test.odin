package features

import "../core"
import "../shared"
import "core:testing"

@(private = "file")
settings_center :: proc(s: ^Settings_State, node: int) -> shared.Vec2 {
	r := s.tree.nodes[node].rect
	return {r.x + r.w / 2, r.y + r.h / 2}
}

@(private = "file")
click :: proc(s: ^Settings_State, node: int) -> core.Navigation {
	p := settings_center(s, node) // scale == 1 at 1440x900
	update_settings(s, {shared.Mouse_Input{position = p, pressed = true}})
	return update_settings(s, {shared.Mouse_Input{position = p, released = true}})
}

@(private = "file")
back_node :: proc(s: ^Settings_State) -> int {
	list, count := core.ui_buttons(&s.tree)
	return list[count - 1]
}

// ============================================================================
// Feature: choosing the cursor in Settings
//   Rule: every style has a button; the chosen one is marked and focused on
//         entry, and picking another changes Settings_State.cursor at once.
// ============================================================================

@(test)
given_a_new_config_when_read_then_the_cursor_is_the_quill :: proc(t: ^testing.T) {
	testing.expect_value(t, core.default_config().cursor, core.Cursor_Style.Quill)
}

@(test)
given_settings_open_when_laid_out_then_every_cursor_has_a_button_and_the_chosen_one_has_focus :: proc(
	t: ^testing.T,
) {
	// Given: the config's cursor is the quill.
	ctx := test_ctx()
	ctx.config = core.default_config()
	// When: Settings opens.
	s := init_settings(&ctx, .Audio)
	// Then: one button per style plus Back, all inside the screen, quill focused.
	_, count := core.ui_buttons(&s.tree)
	testing.expect_value(t, count, len(core.Cursor_Style) + 1)
	for node in s.cursor_nodes {
		r := s.tree.nodes[node].rect
		testing.expect(t, r.x >= 0 && r.x + r.w <= shared.DESIGN_W, "button within width")
		testing.expect(t, r.y >= 0 && r.y + r.h <= shared.DESIGN_H, "button within height")
	}
	testing.expect_value(t, s.ix.focus, s.cursor_nodes[.Quill])
	testing.expect_value(t, s.cursor, core.Cursor_Style.Quill)
}

@(test)
given_settings_open_when_a_cursor_button_is_clicked_then_that_style_is_chosen :: proc(
	t: ^testing.T,
) {
	// Given: Settings with the quill chosen.
	ctx := test_ctx()
	ctx.config = core.default_config()
	s := init_settings(&ctx, .Audio)
	// When: the compass button is clicked.
	nav := click(&s, s.cursor_nodes[.Compass])
	// Then: the compass is chosen, marked, and the screen stays.
	testing.expect(t, nav == nil, "picking a cursor stays on Settings")
	testing.expect_value(t, s.cursor, core.Cursor_Style.Compass)
	b := s.tree.nodes[s.cursor_nodes[.Compass]].kind.(core.Button)
	testing.expect_value(t, b.normal_color, SETTINGS_CHOSEN)
	q := s.tree.nodes[s.cursor_nodes[.Quill]].kind.(core.Button)
	testing.expect_value(t, q.normal_color, SETTINGS_REST)

	screen: Screen_State = s
	style, ok := settings_cursor(&screen)
	testing.expect(t, ok)
	testing.expect_value(t, style, core.Cursor_Style.Compass)
}

@(test)
given_settings_open_when_keys_move_focus_and_confirm_then_the_focused_style_is_chosen :: proc(
	t: ^testing.T,
) {
	// Given: Settings with the first style (System) chosen and focused.
	ctx := test_ctx()
	ctx.config = core.default_config()
	ctx.config.cursor = .System
	s := init_settings(&ctx, .Audio)
	// When: Right, Down, Confirm.
	update_settings(&s, {shared.Key_Input{.Right}})
	update_settings(&s, {shared.Key_Input{.Down}})
	update_settings(&s, {shared.Key_Input{.Confirm}})
	// Then: the style one column right, one row down is chosen.
	want := core.Cursor_Style(1 + SETTINGS_PER_ROW)
	testing.expect_value(t, s.cursor, want)
	// And: Down from the last row reaches Back, and Down again wraps to the top.
	update_settings(&s, {shared.Key_Input{.Down}})
	testing.expect_value(t, s.ix.focus, back_node(&s))
	update_settings(&s, {shared.Key_Input{.Down}})
	testing.expect_value(t, s.ix.focus, s.cursor_nodes[core.Cursor_Style(1)])
}

@(test)
given_settings_open_when_back_is_used_then_the_main_menu_is_requested :: proc(t: ^testing.T) {
	ctx := test_ctx()
	s := init_settings(&ctx, .Audio)
	_, clicked := click(&s, back_node(&s)).(core.Go_Main_Menu)
	testing.expect(t, clicked, "the Back button returns to the menu")
	_, pressed := update_settings(&s, {shared.Key_Input{.Back}}).(core.Go_Main_Menu)
	testing.expect(t, pressed, "the Back key returns to the menu")
}

@(test)
given_settings_open_when_f2_changes_the_cursor_then_the_picker_follows :: proc(t: ^testing.T) {
	ctx := test_ctx()
	ctx.config = core.default_config()
	screen: Screen_State = init_settings(&ctx, .Audio)
	settings_set_cursor(&screen, .Staff)
	s := screen.(Settings_State)
	testing.expect_value(t, s.cursor, core.Cursor_Style.Staff)
	b := s.tree.nodes[s.cursor_nodes[.Staff]].kind.(core.Button)
	testing.expect_value(t, b.normal_color, SETTINGS_CHOSEN)
}
