package hot_reload

import "core:testing"

// ============================================================================
// Feature: optional host effects stay inside ABI v3
//   Rule: fields appended after `end_clip` are optional. A module accepts any
//         v3 host that has the base table, and uses an effect only when the
//         host's struct_size covers it and the callback is set.
// ============================================================================

@(private = "file")
test_begin_layer :: proc "c" (_: rawptr, _, _, _, _: f32) -> u32 { return 1 }
@(private = "file")
test_end_layer :: proc "c" (_: rawptr) {  }
@(private = "file")
test_draw_melt :: proc "c" (_: rawptr, _, _, _, _: f32, _, _, _, _: f32) {  }

@(private = "file")
full_host :: proc() -> Host_API {
	return {
		abi_version = ABI_VERSION,
		struct_size = u32(size_of(Host_API)),
		begin_layer = test_begin_layer,
		end_layer = test_end_layer,
		draw_melt = test_draw_melt,
	}
}

@(test)
given_a_v3_host_built_before_layers_existed_when_checked_then_it_is_accepted_without_layers :: proc(
	t: ^testing.T,
) {
	host := full_host()
	host.struct_size = HOST_API_V3_BASE_SIZE

	testing.expect(t, host_api_is_compatible(&host), "the base v3 table is enough")
	testing.expect(t, !host_api_has_layers(&host), "layer fields lie beyond its struct_size")
}

@(test)
given_a_host_with_layer_callbacks_when_checked_then_layers_are_available :: proc(t: ^testing.T) {
	host := full_host()
	testing.expect(t, host_api_is_compatible(&host), "compatible")
	testing.expect(t, host_api_has_layers(&host), "layers available")
}

@(test)
given_a_full_size_host_with_a_missing_callback_when_checked_then_layers_are_unavailable :: proc(
	t: ^testing.T,
) {
	host := full_host()
	host.draw_melt = nil
	testing.expect(t, !host_api_has_layers(&host), "every layer callback is required")
}

@(test)
given_a_host_too_small_or_from_another_abi_when_checked_then_it_is_rejected :: proc(
	t: ^testing.T,
) {
	host := full_host()
	host.struct_size = HOST_API_V3_BASE_SIZE - 1
	testing.expect(t, !host_api_is_compatible(&host), "smaller than the base table")

	host = full_host()
	host.abi_version = ABI_VERSION + 1
	testing.expect(t, !host_api_is_compatible(&host), "another ABI version")
	testing.expect(t, !host_api_is_compatible(nil), "no host")
}

// ============================================================================
// Feature: the cursor callback is optional inside ABI v3
//   Rule: a module draws its own cursor only when the host can hide the OS
//         cursor: the field lies inside struct_size and is set.
// ============================================================================

@(private = "file")
test_set_cursor_visible :: proc "c" (_: rawptr, _: u32) {  }

@(test)
given_a_host_with_the_cursor_callback_when_checked_then_the_cursor_is_available :: proc(
	t: ^testing.T,
) {
	host := full_host()
	host.set_cursor_visible = test_set_cursor_visible
	testing.expect(t, host_api_has_cursor(&host), "cursor callback available")
}

@(test)
given_a_host_built_before_the_cursor_callback_when_checked_then_the_cursor_is_unavailable :: proc(
	t: ^testing.T,
) {
	host := full_host()
	host.set_cursor_visible = test_set_cursor_visible
	host.struct_size = u32(offset_of(Host_API, set_cursor_visible))
	testing.expect(t, host_api_is_compatible(&host), "still a compatible v3 host")
	testing.expect(t, host_api_has_layers(&host), "its layers still count")
	testing.expect(t, !host_api_has_cursor(&host), "the field lies beyond its struct_size")

	host = full_host()
	testing.expect(t, !host_api_has_cursor(&host), "a nil callback is unavailable")
}
