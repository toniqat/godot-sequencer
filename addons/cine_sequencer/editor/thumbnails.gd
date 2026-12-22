@tool
extends Node
## Thumbnails of the Camera Cut row (UE Sequencer style): what a cut's camera sees at a frame,
## scene included. Each one is rendered offscreen by a SubViewport that shares the edited scene's
## World3D: the preview is moved to the thumbnail's time, the viewport renders one frame, the image
## is kept and the preview goes back to the playhead. So while thumbnails render, the 3D view shows
## those times for a frame each.
##
## The timeline asks for a thumbnail with texture() while it draws (begin_draw() first); what it
## asked for and is missing or stale is rendered one per editor frame once nothing has changed for
## DELAY seconds (an edit, a zoom, a drag). invalidate() marks every thumbnail stale (they are still
## drawn until their new image is in). Editor only, no class_name.

signal updated

## Seconds without edits, zooms or drags before rendering starts.
const DELAY := 0.4
## Thumbnails kept, at most.
const MAX_ENTRIES := 800

## preview.gd of the panel.
var preview: RefCounted
## () -> bool: false while rendering must wait (a drag, Pilot).
var can_render: Callable
## Pixel height of a rendered thumbnail.
var pixel_h := 60

var _vp: SubViewport
var _cam: Camera3D
## CineSection -> {frame: {tex: Texture2D or null, gen: int}}
var _cache: Dictionary = {}
var _count := 0
var _gen := 0
## Wanted thumbnails in drawing order: [{section, frame, t}]
var _wanted: Array = []
var _wanted_keys: Dictionary = {}
var _quiet := 0.0
var _busy := false
var _job: Dictionary = {}          # the thumbnail being rendered while _busy


func _ready() -> void:
	_vp = SubViewport.new()
	_vp.name = "CutThumbnails"
	_vp.own_world_3d = false
	_vp.disable_3d = false
	_vp.gui_disable_input = true
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_cam = Camera3D.new()
	_vp.add_child(_cam)
	add_child(_vp)
	_cam.current = true


func _exit_tree() -> void:
	if RenderingServer.frame_post_draw.is_connected(_on_drawn):
		RenderingServer.frame_post_draw.disconnect(_on_drawn)
	_busy = false
	_job = {}


## Width / height of a thumbnail: the project's viewport aspect.
static func aspect() -> float:
	var w := float(ProjectSettings.get_setting("display/window/size/viewport_width", 1152))
	var h := float(ProjectSettings.get_setting("display/window/size/viewport_height", 648))
	return w / h if h > 0.0 else 16.0 / 9.0


## Forgets every thumbnail (another sequence or scene).
func clear() -> void:
	_cache.clear()
	_count = 0
	_wanted.clear()
	_wanted_keys.clear()


## Marks every thumbnail stale: they are rendered again (after DELAY, at once when now).
func invalidate(now := false) -> void:
	_gen += 1
	_quiet = 0.0 if now else DELAY
	_prune()
	updated.emit()


## Something is changing (a zoom): wait DELAY before rendering.
func poke() -> void:
	_quiet = DELAY


func begin_draw() -> void:
	_wanted.clear()
	_wanted_keys.clear()


## The thumbnail of a cut at a frame (t: its time in seconds), or the nearest one of the same cut
## until it is rendered, or null. Asks for it when it is missing or stale.
func texture(section: CineSection, frame: int, t: float) -> Texture2D:
	var per: Dictionary = _cache.get(section, {})
	var e: Variant = per.get(frame)
	if e == null or e.gen != _gen:
		var key := "%d:%d" % [section.get_instance_id(), frame]
		if not _wanted_keys.has(key):
			_wanted_keys[key] = true
			_wanted.append({"section": section, "frame": frame, "t": t})
	if e != null and e.tex != null:
		return e.tex
	var best: Texture2D = null
	var best_d := 1 << 30
	for f in per:
		var d := absi(int(f) - frame)
		if d < best_d and per[f].tex != null:
			best_d = d
			best = per[f].tex
	return best


func _process(delta: float) -> void:
	if _busy:
		return
	if _quiet > 0.0:
		_quiet -= delta
		return
	if _wanted.is_empty() or preview == null or not preview.is_ready() or preview.is_playing() \
			or preview.is_suspended():
		return
	if can_render.is_valid() and not can_render.call():
		_quiet = DELAY
		return
	_render(_wanted.pop_front())


func _render(job: Dictionary) -> void:
	var s: CineSection = job.section
	var frame: int = job.frame
	var root: Node = preview.root()
	var cuts: CineTrack = preview.sequence.find_master("Camera Cut") if preview.sequence != null else null
	if root == null or not is_instance_valid(root) or root.get_viewport() == null \
			or not (cuts is CineCameraCutTrack) or not cuts.sections.has(s):
		return
	var world: World3D = root.get_viewport().find_world_3d()
	if world == null:
		return
	# The scene at the thumbnail's time.
	preview.player.seek(job.t)
	var ctx: CineContext = preview.context()
	var state: CineCameraState = cuts.camera_state(s.params.get("camera", &""), ctx) if ctx != null else null
	if state == null:
		preview.reapply()
		_store(s, frame, null)
		return
	var h := maxi(pixel_h, 8)
	_vp.size = Vector2i(maxi(int(round(h * aspect())), 8), h)
	_vp.world_3d = world
	state.apply_to(_cam)
	_cam.make_current()
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_busy = true
	_job = job
	# Not await: a window that is not drawn (minimized) never emits it, and a coroutine still waiting
	# when the editor closes keeps the scene's World3D and the sequence (4.5 crashed at exit).
	RenderingServer.frame_post_draw.connect(_on_drawn, CONNECT_ONE_SHOT)


func _on_drawn() -> void:
	var s: CineSection = _job.section
	var frame: int = _job.frame
	_busy = false
	_job = {}
	var img := _vp.get_texture().get_image()
	# Back to the playhead before anything else draws.
	if preview.is_ready():
		preview.reapply()
	_store(s, frame, ImageTexture.create_from_image(img) if img != null and not img.is_empty() else null)


func _store(s: CineSection, frame: int, tex: Texture2D) -> void:
	if not _cache.has(s):
		_cache[s] = {}
	if not _cache[s].has(frame):
		_count += 1
	_cache[s][frame] = {"tex": tex, "gen": _gen}
	if _count > MAX_ENTRIES:
		_trim(s, frame)
	updated.emit()


## Drops the cuts no longer in the sequence.
func _prune() -> void:
	var cuts: CineTrack = preview.sequence.find_master("Camera Cut") \
			if preview != null and preview.sequence != null else null
	for s in _cache.keys():
		if cuts == null or not cuts.sections.has(s):
			_count -= _cache[s].size()
			_cache.erase(s)


## Too many thumbnails: keeps those wanted by the last draw and the one just rendered.
func _trim(last: CineSection, last_frame: int) -> void:
	var keep := {}
	for w in _wanted + [{"section": last, "frame": last_frame}]:
		var e: Variant = _cache.get(w.section, {}).get(w.frame)
		if e != null:
			if not keep.has(w.section):
				keep[w.section] = {}
			keep[w.section][w.frame] = e
	_cache = keep
	_count = 0
	for s in _cache:
		_count += _cache[s].size()
