package platform

import "../shared"
import "base:runtime"
import "core:strings"
import rl "vendor:raylib"

Font_Key :: struct {
	filepath:  string,
	base_size: i32,
}

// Extra rasterizations made below a font's base size. Drawing a 64px atlas at
// ~12px with bilinear filtering skips most texels and turns small text to mush,
// so each size is drawn from the smallest atlas that is at least that large.
FONT_SIZE_LADDER :: [?]i32{12, 16, 20, 26, 34, 46}
FONT_MAX_SIZES :: len(FONT_SIZE_LADDER) + 1

Font_Sizes :: struct {
	fonts: [FONT_MAX_SIZES]rl.Font, // ascending base size; last one is the requested base
	count: int,
}

// Font_Manager handles loading, storing, and unloading font assets safely.
Font_Manager :: struct {
	fonts:     map[shared.Font_Id]Font_Sizes,
	font_keys: map[Font_Key]shared.Font_Id,
	next_id:   u32,
	allocator: runtime.Allocator,
}

STAR_GLYPHS :: [?]i32 {
	0x2605, // ★
	0x2606, // ☆
}

// init_font_manager allocates and initializes an empty font manager.
init_font_manager :: proc(allocator := context.allocator) -> Font_Manager {
	return Font_Manager {
		fonts = make(map[shared.Font_Id]Font_Sizes, 8, allocator),
		font_keys = make(map[Font_Key]shared.Font_Id, 8, allocator),
		next_id = 1,
		allocator = allocator,
	}
}

destroy_font_manager :: proc(manager: ^Font_Manager) {
	for _, sizes in manager.fonts {
		unload_font_sizes(sizes)
	}
	for key, _ in manager.font_keys {
		delete(key.filepath, manager.allocator)
	}
	delete(manager.fonts)
	delete(manager.font_keys)
}

load_font_from_file :: proc(
	manager: ^Font_Manager,
	filepath: cstring,
	base_size: i32 = 64, // Rasterize at a crisp high resolution (e.g., 64px) so scaling down looks sharp
) -> (
	shared.Font_Id,
	bool,
) {
	key := Font_Key {
		filepath  = string(filepath),
		base_size = base_size,
	}
	if id, ok := manager.font_keys[key]; ok {
		return id, true
	}

	codepoints := make([dynamic]rune, context.temp_allocator)
	// Standard printable ASCII
	for r in 32 ..= 126 {
		append(&codepoints, rune(r))
	}
	// Latin-1 supplement: × ÷ · « used by move chips, banners and rule cards
	for r in 0xA0 ..= 0xFF {
		append(&codepoints, rune(r))
	}
	append(&codepoints, '→') // U+2192, rule cards ("a = b  →  a × c = b × c")
	// Star rating glyphs (supported by latinmodern-math.ttf)
	append(&codepoints, '−') // U+2212 MINUS SIGN
	append(&codepoints, '∈') // U+2208, equivalence note ("for every x ∈ ℝ")
	append(&codepoints, 'ℝ') // U+211D
	// LOGIC formulas and laws (¬ is in Latin-1); DejaVu Sans has them all.
	for r in ([]rune{'∧', '∨', '↔', '≡', '⊤', '⊥'}) {
		append(&codepoints, r)
	}
	append(&codepoints, '★') // U+2605
	append(&codepoints, '☆') // U+2606

	sizes: Font_Sizes
	for ladder_size in FONT_SIZE_LADDER {
		if ladder_size >= base_size { break }
		if f, ok := load_font_size(filepath, ladder_size, codepoints[:]); ok {
			sizes.fonts[sizes.count] = f
			sizes.count += 1
		}
	}
	base_font, base_ok := load_font_size(filepath, base_size, codepoints[:])
	if !base_ok {
		unload_font_sizes(sizes)
		return shared.INVALID_FONT_ID, false
	}
	sizes.fonts[sizes.count] = base_font
	sizes.count += 1

	id := shared.Font_Id(manager.next_id)
	manager.next_id += 1
	manager.fonts[id] = sizes
	stored_path, err := strings.clone(key.filepath, manager.allocator)
	if err != nil {
		unload_font_sizes(sizes)
		delete_key(&manager.fonts, id)
		return shared.INVALID_FONT_ID, false
	}
	key.filepath = stored_path
	manager.font_keys[key] = id

	return id, true
}

@(private = "file")
load_font_size :: proc(filepath: cstring, size: i32, codepoints: []rune) -> (rl.Font, bool) {
	f := rl.LoadFontEx(filepath, size, raw_data(codepoints), i32(len(codepoints)))
	if f.texture.id == 0 { return {}, false }
	rl.SetTextureFilter(f.texture, .BILINEAR)
	return f, true
}

@(private = "file")
unload_font_sizes :: proc(sizes: Font_Sizes) {
	for i in 0 ..< sizes.count { rl.UnloadFont(sizes.fonts[i]) }
}

// get_font retrieves the raylib font best suited to drawing at `px` pixels:
// the smallest rasterization at least that large, else the largest one.
get_font :: proc(manager: ^Font_Manager, id: shared.Font_Id, px: i32) -> (rl.Font, bool) {
	sizes, ok := manager.fonts[id]
	if !ok || sizes.count == 0 { return {}, false }
	for i in 0 ..< sizes.count {
		if sizes.fonts[i].baseSize >= px { return sizes.fonts[i], true }
	}
	return sizes.fonts[sizes.count - 1], true
}
