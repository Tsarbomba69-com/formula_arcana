package core

import "../shared"
// Generic widget tree + layout. Knows NOTHING about screens or game messages:
// a button just carries an `action` id, and the owning feature decides what it means.
// The whole tree is value-typed: fixed array, children by index, copy-safe.
UI_MAX_NODES :: 64 // the LOGIC screen: LOGIC_MAX_TILES tiles + logic.MAX_MOVES cards + 5 buttons
UI_MAX_CHILDREN :: 8
UI_MAX_LINES :: 4
DEFAULT_LINE_HEIGHT_SCALE :: 1.0
BUTTON_FONT_SIZE :: 20

Insets :: struct {
	top, right, bottom, left: f32,
}

Direction :: enum {
	Vertical,
	Horizontal,
}

Alignment :: enum {
	Start,
	Center,
	End,
}

// ---- Node kinds ------------------------------------------------------------

Container :: struct {
	direction: Direction,
	alignment: Alignment, // cross-axis alignment of children
	spacing:   f32,
	padding:   Insets,
	width:     f32, // 0 == fit content
	height:    f32, // 0 == fit content
}

Text :: struct {
	content:           string,
	font_size:         i32,
	line_height_scale: f32, // 0 uses DEFAULT_LINE_HEIGHT_SCALE
	color:             shared.Color,
	is_bold:           bool,
	font:              shared.Font_Id,
	align:             Alignment, // line alignment inside the node's own box
	max_width:         f32, // 0 == never wrap
	// -- layout output (filled by ui_layout; byte ranges into `content`) --
	line_count:        int,
	lines:             [UI_MAX_LINES][2]int,
}

Button :: struct {
	label:         string,
	action:        int, // opaque id; the owning feature maps it to behaviour
	width:         f32, // 0 == fit content
	height:        f32, // 0 == default button height
	font:          shared.Font_Id,
	normal_color:  shared.Color,
	hover_color:   shared.Color,
	pressed_color: shared.Color,
	padding:       Insets,
}

// Scroll_View fixes the visible area of one content child. Scroll offsets are
// held in Scroll_State, not in the tree, so UI_Tree remains copy-safe.
Scroll_View :: struct {
	width, height: f32,
}

UI_Background_Type :: enum {
	None,
	Color,
	Image,
}

UI_Background :: struct {
	type:       UI_Background_Type,
	color:      shared.Color,
	texture_id: shared.Texture_Id,
}

UI_Border :: struct {
	color:     shared.Color,
	thickness: f32,
}

Node_Kind :: union {
	Container,
	Text,
	Button,
	Scroll_View,
}

Node :: struct {
	kind:           Node_Kind,
	rect:           shared.Rect, // filled by ui_layout
	children:       [UI_MAX_CHILDREN]int,
	child_count:    int,
	background:     UI_Background,
	border:         UI_Border,
	content_extent: shared.Vec2,
}

UI_Tree :: struct {
	nodes: [UI_MAX_NODES]Node,
	count: int,
	root:  int,
}

// Scroll_State stores one design-space offset per viewport node. The caller
// owns the state and may copy it together with its screen state.
Scroll_State :: struct {
	offsets: [UI_MAX_NODES]shared.Vec2,
}

// ---- Interaction state lives OUTSIDE the nodes ------------------------------
// Exactly one focus; at most one hover; at most one pressed.

Interaction :: struct {
	focus:   int, // node index
	hover:   Maybe(int),
	pressed: Maybe(int),
}

Button_Visual :: enum {
	Rest,
	Hover,
	Pressed,
	Focused,
}

Font :: struct {
	path:      string,
	is_loaded: bool,
	base_size: i32,
	// raw_font: rl.Font,
}

button_visual :: proc(ix: Interaction, i: int) -> Button_Visual {
	if p, ok := ix.pressed.?; ok && p == i { return .Pressed }
	if h, ok := ix.hover.?; ok && h == i { return .Hover }
	if ix.focus == i { return .Focused }
	return .Rest
}

// ---- Building --------------------------------------------------------------

// Bottom-up: add leaves first, then the parent with its children's indices.
// The last node added becomes the root.
ui_add :: proc(t: ^UI_Tree, kind: Node_Kind, children: ..int) -> int {
	assert(t.count < UI_MAX_NODES, "UI_MAX_NODES exceeded")
	assert(len(children) <= UI_MAX_CHILDREN, "UI_MAX_CHILDREN exceeded")

	idx := t.count
	t.count += 1

	n := &t.nodes[idx]
	n^ = {
		kind        = kind,
		child_count = len(children),
	}
	for c, i in children {
		n.children[i] = c
	}

	t.root = idx
	return idx
}

// ---- Queries ---------------------------------------------------------------

// Button node indices in creation order (== visual order when built top to bottom).
ui_buttons :: proc(t: ^UI_Tree) -> (list: [UI_MAX_NODES]int, count: int) {
	for i in 0 ..< t.count {
		if _, ok := t.nodes[i].kind.(Button); ok {
			list[count] = i
			count += 1
		}
	}
	return
}

ui_first_button :: proc(t: ^UI_Tree) -> int {
	list, count := ui_buttons(t)
	return count > 0 ? list[0] : 0
}

// `p` is in design space.
ui_button_at :: proc(t: ^UI_Tree, p: shared.Vec2) -> (idx: int, ok: bool) {
	for i in 0 ..< t.count {
		if _, is_button := t.nodes[i].kind.(Button);
		   is_button && shared.contains_point(t.nodes[i].rect, p) {
			return i, true
		}
	}
	return 0, false
}

// Returns a visible button under p, respecting each ancestor scroll viewport.
ui_button_at_scroll :: proc(
	t: ^UI_Tree,
	state: Scroll_State,
	p: shared.Vec2,
) -> (
	idx: int,
	ok: bool,
) {
	for i in 0 ..< t.count {
		if _, is_button := t.nodes[i].kind.(Button); !is_button { continue }
		if !shared.contains_point(t.nodes[i].rect, p) { continue }
		visible := true
		for viewport_idx in 0 ..< t.count {
			if _, is_view := t.nodes[viewport_idx].kind.(Scroll_View); !is_view { continue }
			if ui_is_descendant(t, i, viewport_idx) &&
			   !shared.contains_point(t.nodes[viewport_idx].rect, p) {
				visible = false
				break
			}
		}
		if visible { return i, true }
	}
	return 0, false
}

@(private)
ui_is_descendant :: proc(t: ^UI_Tree, node, ancestor: int) -> bool {
	for child in t.nodes[ancestor].children[:t.nodes[ancestor].child_count] {
		if child == node || ui_is_descendant(t, node, child) { return true }
	}
	return false
}

// Clamps and applies a design-space delta, returning the resulting offset.
ui_scroll_by :: proc(
	t: ^UI_Tree,
	state: ^Scroll_State,
	viewport_node: int,
	delta: shared.Vec2,
) -> shared.Vec2 {
	return ui_scroll_to(t, state, viewport_node, state.offsets[viewport_node] + delta)
}

// Sets a design-space offset, clamped to the content overflow on each axis.
ui_scroll_to :: proc(
	t: ^UI_Tree,
	state: ^Scroll_State,
	viewport_node: int,
	offset: shared.Vec2,
) -> shared.Vec2 {
	assert(viewport_node >= 0 && viewport_node < t.count)
	assert(t.nodes[viewport_node].child_count == 1)
	n := &t.nodes[viewport_node]
	_, ok := n.kind.(Scroll_View)
	assert(ok)
	if !ui_is_finite(offset.x) || !ui_is_finite(offset.y) { return state.offsets[viewport_node] }
	state.offsets[viewport_node] = {
		clamp(offset.x, 0, max(n.content_extent.x - n.rect.w, 0)),
		clamp(offset.y, 0, max(n.content_extent.y - n.rect.h, 0)),
	}
	return state.offsets[viewport_node]
}

// Applies a vertical scroll delta to an arbitrary set of tree nodes.
ui_scroll_nodes_by :: proc(t: ^UI_Tree, nodes: []int, delta: f32) {
	if !ui_is_finite(delta) { return }
	for node in nodes {
		assert(node >= 0 && node < t.count)
		t.nodes[node].rect.y -= delta
	}
}

@(private)
ui_is_finite :: proc(value: f32) -> bool {
	return value == value && abs(value) < 3.402823466e+38
}

// dir: +1 next, -1 previous. Wraps around.
ui_focus_step :: proc(t: ^UI_Tree, ix: ^Interaction, dir: int) {
	list, count := ui_buttons(t)
	if count == 0 { return }
	cur := 0
	for i in 0 ..< count {
		if list[i] == ix.focus { cur = i }
	}
	ix.focus = list[(cur + dir + count) % count]
}

// ---- Text wrapping ---------------------------------------------------------

@(private)
text_push_line :: proc(k: ^Text, start, end: int) {
	assert(k.line_count < UI_MAX_LINES, "UI_MAX_LINES exceeded")
	k.lines[k.line_count] = {start, end}
	k.line_count += 1
}

// Greedy word wrap on spaces. Fills k.lines, returns the widest line.
text_wrap :: proc(k: ^Text, measure: shared.Measure_Text) -> (width: f32) {
	k.line_count = 0
	s := k.content

	if k.max_width <= 0 {
		text_push_line(k, 0, len(s))
	} else {
		start, last_space, i := 0, -1, 0
		for i <= len(s) {
			if i == len(s) || s[i] == ' ' {
				if last_space >= 0 && measure(s[start:i], k.font_size, k.font) > k.max_width {
					text_push_line(k, start, last_space)
					start = last_space + 1
					last_space = -1
					continue // re-test this same space against the new line
				}
				last_space = i
			}
			i += 1
		}
		text_push_line(k, start, len(s))
	}

	for ln in k.lines[:k.line_count] {
		width = max(width, measure(k.content[ln[0]:ln[1]], k.font_size, k.font))
	}
	return
}

// ---- Layout ----------------------------------------------------------------

// `design` is the available area in design units. Centers the root in it.
ui_layout :: proc(t: ^UI_Tree, design: shared.Vec2, measure: shared.Measure_Text) {
	ui_measure(t, t.root, measure)
	t.nodes[t.root].rect = shared.Rect{0, 0, design.x, design.y}
	ui_place(t, t.root, {0, 0})
}

// Measures and places a tree, then applies each viewport's clamped scroll offset.
ui_layout_scroll :: proc(
	t: ^UI_Tree,
	design: shared.Vec2,
	measure: shared.Measure_Text,
	state: Scroll_State,
) {
	ui_layout(t, design, measure)
	ui_apply_scroll(t, t.root, state, {0, 0})
}

@(private)
ui_apply_scroll :: proc(t: ^UI_Tree, i: int, state: Scroll_State, inherited: shared.Vec2) {
	n := &t.nodes[i]
	n.rect.x -= inherited.x
	n.rect.y -= inherited.y
	shift := inherited
	if _, is_view := n.kind.(Scroll_View); is_view {
		shift += state.offsets[i]
	}
	for child in n.children[:n.child_count] {
		ui_apply_scroll(t, child, state, shift)
	}
}

// Pass 1 (bottom-up): compute each node's size.
ui_measure :: proc(t: ^UI_Tree, i: int, measure: shared.Measure_Text) -> shared.Vec2 {
	n := &t.nodes[i]
	size: shared.Vec2

	switch &k in n.kind {
	case nil:
	case Text:
		w := text_wrap(&k, measure)
		size = {w, f32(k.line_count) * text_line_height(k)}
	case Button:
		w := measure(k.label, BUTTON_FONT_SIZE, k.font) + k.padding.left + k.padding.right
		if k.width > 0 { w = k.width }
		h := f32(BUTTON_FONT_SIZE) + k.padding.top + k.padding.bottom
		if k.height > 0 { h = k.height }
		size = {w, h}
	case Scroll_View:
		assert(n.child_count == 1, "Scroll_View requires exactly one content child")
		content_size := ui_measure(t, n.children[0], measure)
		n.content_extent = content_size
		size = {k.width, k.height}
	case Container:
		main_axis, cross_axis: f32
		for c in n.children[:n.child_count] {
			cs := ui_measure(t, c, measure)
			if k.direction == .Vertical {
				main_axis += cs.y
				cross_axis = max(cross_axis, cs.x)
			} else {
				main_axis += cs.x
				cross_axis = max(cross_axis, cs.y)
			}
		}
		if n.child_count > 1 {
			main_axis += k.spacing * f32(n.child_count - 1)
		}
		size =
			k.direction == .Vertical ? shared.Vec2{cross_axis, main_axis} : shared.Vec2{main_axis, cross_axis}
		size.x += k.padding.left + k.padding.right
		size.y += k.padding.top + k.padding.bottom
		if k.width > 0 { size.x = k.width }
		if k.height > 0 { size.y = k.height }
	}
	n.rect.w, n.rect.h = size.x, size.y
	return size
}

// Pass 2 (top-down): assign absolute positions and center content along both axes.
ui_place :: proc(t: ^UI_Tree, i: int, origin: shared.Vec2) {
	n := &t.nodes[i]
	n.rect.x, n.rect.y = origin.x, origin.y
	if _, is_scroll := n.kind.(Scroll_View); is_scroll {
		child_idx := n.children[0]
		child := &t.nodes[child_idx]
		child.rect.w, child.rect.h = n.content_extent.x, n.content_extent.y
		ui_place(t, child_idx, origin)
		return
	}

	c, is_container := n.kind.(Container)
	if !is_container { return }

	inner_w := n.rect.w - c.padding.left - c.padding.right
	inner_h := n.rect.h - c.padding.top - c.padding.bottom

	cursor_x := origin.x + c.padding.left
	cursor_y := origin.y + c.padding.top
	vertical := c.direction == .Vertical

	// Automatically center content along the main axis if container has extra space
	if vertical {
		total_content_h: f32 = 0
		for ci, idx in n.children[:n.child_count] {
			child := &t.nodes[ci]
			total_content_h += child.rect.h
			if idx > 0 { total_content_h += c.spacing }
		}
		if inner_h > total_content_h {
			cursor_y += (inner_h - total_content_h) / 2
		}
	} else {
		total_content_w: f32 = 0
		for ci, idx in n.children[:n.child_count] {
			child := &t.nodes[ci]
			total_content_w += child.rect.w
			if idx > 0 { total_content_w += c.spacing }
		}
		if inner_w > total_content_w {
			cursor_x += (inner_w - total_content_w) / 2
		}
	}

	cursor := shared.Vec2{cursor_x, cursor_y}

	for ci in n.children[:n.child_count] {
		child := &t.nodes[ci]

		avail := vertical ? inner_w : inner_h
		used := vertical ? child.rect.w : child.rect.h
		offset: f32
		switch c.alignment {
		case .Start:
		case .Center: offset = (avail - used) / 2
		case .End: offset = avail - used
		}

		if vertical {
			ui_place(t, ci, {cursor.x + offset, cursor.y})
			cursor.y += child.rect.h + c.spacing
		} else {
			ui_place(t, ci, {cursor.x, cursor.y + offset})
			cursor.x += child.rect.w + c.spacing
		}
	}
}

set_node_background_image :: proc(t: ^UI_Tree, i: int, texture_id: shared.Texture_Id) {
	n := &t.nodes[i]
	n.background.type = .Image
	n.background.texture_id = texture_id
}

set_node_border :: proc(t: ^UI_Tree, i: int, border: UI_Border) {
	t.nodes[i].border = border
}

text_line_height :: proc(k: Text) -> f32 {
	scale := k.line_height_scale
	if scale <= 0 {
		scale = DEFAULT_LINE_HEIGHT_SCALE
	}
	return f32(k.font_size) * scale
}
