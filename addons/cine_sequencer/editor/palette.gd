@tool
extends RefCounted
## Colours of the drawn parts of the panel (outliner, timeline, range bar), from the editor theme
## (DESIGN_EDITOR 3, UX review D3): rows and backgrounds from the base / dark colours, selection
## and lit toggles from the accent colour, text and icons from the font colour, the playhead from
## the error colour. Read again on NOTIFICATION_THEME_CHANGED. Outside the editor (tests, no
## "Editor" theme type) the fixed dark defaults below. Track colours are fixed hues
## (timeline_view.gd TRACK_COLORS), not themed.
## Editor only, no class_name.

const DEFAULTS := {
	"bg": Color(0.13, 0.14, 0.16),          # timeline background, outside the rows
	"panel": Color(0.15, 0.16, 0.18),       # outliner background
	"ruler": Color(0.1, 0.1, 0.12),
	"tier0": Color(0.21, 0.23, 0.27),       # rows by Rows.tier(): top level
	"tier1": Color(0.19, 0.205, 0.24),      # the rows right below
	"lane": Color(0.16, 0.17, 0.2),         # deeper rows (timeline, striped with lane_alt)
	"lane_alt": Color(0.18, 0.19, 0.22),
	"row": Color(0.17, 0.18, 0.21),         # deeper rows (outliner)
	"line": Color(0, 0, 0, 0.3),            # row separators
	"text": Color(0.86, 0.88, 0.92),
	"dim_text": Color(0.6, 0.62, 0.66),
	"tick": Color(0.55, 0.57, 0.62),
	"head": Color(0.95, 0.3, 0.25),         # playhead
	"accent": Color(1.0, 0.75, 0.3),        # selection, lit toggles
	"selected_row": Color(0.3, 0.42, 0.62, 0.55),
	"ban": Color(1.0, 0.42, 0.36),          # the enable toggle when off, locked section borders
	"box_fill": Color(0.4, 0.6, 1.0, 0.2),
	"box_line": Color(0.4, 0.6, 1.0, 0.8),
	"range_start": Color(0.3, 0.78, 0.38),
	"range_end": Color(0.85, 0.22, 0.22),
	"sel_range": Color(0.35, 0.65, 1.0),    # the selection range (I / O)
	"key": Color(0.88, 0.88, 0.88),         # key fill (neutral)
	"key_line": Color(0, 0, 0, 0.6),        # key outline
	"icon": Color(1, 1, 1),                 # outliner icons (drawn with alphas)
	"shade": Color(0, 0, 0),                # darkening overlays (drawn with alphas)
}


## The palette for a control in the editor theme, DEFAULTS outside it.
static func of(c: Control) -> Dictionary:
	var p := DEFAULTS.duplicate()
	if c == null or not c.has_theme_color(&"base_color", &"Editor"):
		return p
	var col := func(n: String) -> Color: return c.get_theme_color(StringName(n), &"Editor")
	var base: Color = col.call("base_color")
	var d1: Color = col.call("dark_color_1")
	var d2: Color = col.call("dark_color_2")
	var d3: Color = col.call("dark_color_3")
	var font: Color = col.call("font_color")
	var accent: Color = col.call("accent_color")
	var light := base.get_luminance() > 0.5
	p.bg = d2
	p.panel = d1.lerp(d2, 0.5)
	p.ruler = d3
	p.tier0 = base
	p.tier1 = base.lerp(d1, 0.5)
	p.lane = d1
	p.lane_alt = d1.lerp(base, 0.3)
	p.row = d1
	p.line = Color(d3, 0.7)
	p.text = font
	p.dim_text = Color(font, 0.65)
	p.tick = Color(font, 0.6)
	p.head = col.call("error_color")
	p.accent = accent
	p.selected_row = Color(accent, 0.28)
	p.ban = col.call("error_color")
	p.box_fill = col.call("box_selection_fill_color")
	p.box_line = col.call("box_selection_stroke_color")
	p.range_start = col.call("success_color")
	p.range_end = (col.call("error_color") as Color).darkened(0.15)
	p.key = font.lerp(base, 0.1)
	p.key_line = Color(d3.darkened(0.3), 0.8) if not light else Color(0, 0, 0, 0.45)
	p.icon = font
	p.shade = Color(0, 0, 0) if not light else Color(0.25, 0.25, 0.3)
	return p
