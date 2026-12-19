@tool
extends RefCounted
## Guides drawn over the locked 3D view and the preview window (DESIGN_EDITOR 9.3): the picture
## frame of an aspect ratio (the area outside it masked), thirds, a centre cross, action safe (90 %)
## and title safe (80 %) frames. Pure drawing on a Control, no state. Editor only, no class_name.

## Aspect choices of the View menu: label -> ratio (0 = the project window's ratio, -1 = no mask).
const ASPECTS := [["Project", 0.0], ["2.39:1", 2.39], ["1.85:1", 1.85], ["16:9", 16.0 / 9.0],
		["4:3", 4.0 / 3.0], ["1:1", 1.0], ["9:16", 9.0 / 16.0], ["None", -1.0]]
const DEFAULTS := {"aspect": 0, "thirds": false, "cross": false, "safe": false, "mask_alpha": 0.6}


static func project_aspect() -> float:
	var w := float(ProjectSettings.get_setting("display/window/size/viewport_width", 1920))
	var h := float(ProjectSettings.get_setting("display/window/size/viewport_height", 1080))
	return w / h if w > 0.0 and h > 0.0 else 16.0 / 9.0


## Ratio of an ASPECTS index (-1 = no frame).
static func ratio_of(index: int) -> float:
	var r: float = ASPECTS[clampi(index, 0, ASPECTS.size() - 1)][1]
	return project_aspect() if r == 0.0 else r


## The picture frame inside a view of `size`: the largest rect of `ratio` centred (the whole view
## when ratio <= 0).
static func frame_rect(size: Vector2, ratio: float) -> Rect2:
	if ratio <= 0.0 or size.x <= 0.0 or size.y <= 0.0:
		return Rect2(Vector2.ZERO, size)
	var w := size.x
	var h := w / ratio
	if h > size.y:
		h = size.y
		w = h * ratio
	return Rect2((size - Vector2(w, h)) * 0.5, Vector2(w, h))


## A rect shrunk to `fraction` of its size around its centre.
static func inset(r: Rect2, fraction: float) -> Rect2:
	var s := r.size * fraction
	return Rect2(r.position + (r.size - s) * 0.5, s)


static func draw(c: Control, opts: Dictionary) -> void:
	var o := DEFAULTS.duplicate()
	o.merge(opts, true)
	var size := c.size
	var ratio := ratio_of(int(o.aspect))
	var f := frame_rect(size, ratio)
	var mask := Color(0, 0, 0, float(o.mask_alpha))
	if ratio > 0.0:
		if f.position.y > 0.5:
			c.draw_rect(Rect2(0, 0, size.x, f.position.y), mask)
			c.draw_rect(Rect2(0, f.end.y, size.x, size.y - f.end.y), mask)
		if f.position.x > 0.5:
			c.draw_rect(Rect2(0, f.position.y, f.position.x, f.size.y), mask)
			c.draw_rect(Rect2(f.end.x, f.position.y, size.x - f.end.x, f.size.y), mask)
	var line := Color(1, 1, 1, 0.45)
	if o.thirds:
		for i in range(1, 3):
			var x := f.position.x + f.size.x * i / 3.0
			var y := f.position.y + f.size.y * i / 3.0
			c.draw_line(Vector2(x, f.position.y), Vector2(x, f.end.y), line)
			c.draw_line(Vector2(f.position.x, y), Vector2(f.end.x, y), line)
	if o.cross:
		var m := f.get_center()
		var k := minf(f.size.x, f.size.y) * 0.03
		c.draw_line(m - Vector2(k, 0), m + Vector2(k, 0), line, 1.5)
		c.draw_line(m - Vector2(0, k), m + Vector2(0, k), line, 1.5)
	if o.safe:
		c.draw_rect(inset(f, 0.9), Color(0.4, 1.0, 0.4, 0.5), false)
		c.draw_rect(inset(f, 0.8), Color(1.0, 0.9, 0.3, 0.5), false)
