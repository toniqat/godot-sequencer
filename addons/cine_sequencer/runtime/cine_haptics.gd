@tool
class_name CineHaptics
extends RefCounted
## Haptic output of a CinePlayer (Haptic track, Shake sections with haptic > 0, impulses).
##
## A request is a Dictionary:
##   {weak: float, strong: float, ms: int}   run the pad motors (0..1) for ms milliseconds
##   {kind: StringName}                      a one-shot feedback ("light", "heavy", "success"...)
##   {stop: true}                            stop
## It goes to CinePlayer.haptic_sink when set. Otherwise to the autoload named "Haptics" when the
## project has one (the godot-haptics plugin: rumble(), play(Kind), stop()), else to Godot's
## Input (joypad vibration, vibrate_handheld on mobile). Never in the editor preview.

const AUTOLOAD := "Haptics"
## Continuous rumble: re-sent this often (seconds) with a slightly longer duration, so the motors
## never stop between two updates.
const REFRESH := 0.08
const REFRESH_MS := 140
## Below this the motors are stopped.
const MIN_LEVEL := 0.02
## A change larger than this is sent at once instead of waiting for the next refresh.
const MIN_CHANGE := 0.08

## Pulse values for one-shot kinds when the Haptics autoload is missing: [weak, strong, ms].
const KIND_FALLBACK := {
	"select": [0.15, 0.0, 20], "light": [0.3, 0.0, 40], "medium": [0.4, 0.4, 60],
	"heavy": [0.6, 1.0, 90], "soft": [0.4, 0.1, 70], "rigid": [0.2, 0.7, 40],
	"success": [0.3, 0.5, 120], "warning": [0.5, 0.5, 160], "error": [0.7, 0.8, 220],
}
const KINDS := ["select", "light", "medium", "heavy", "soft", "rigid", "success", "warning", "error"]


## Sends one request through the player's sink or the default output.
static func send(player: Object, req: Dictionary) -> void:
	if player == null:
		return
	if player.get("in_editor") or not player.get("haptics_enabled"):
		return
	var scale: float = player.get("haptic_scale")
	if not req.has("stop"):
		if scale <= 0.0:
			return
		if req.has("weak") or req.has("strong"):
			req = req.duplicate()
			req["weak"] = clampf(float(req.get("weak", 0.0)) * scale, 0.0, 1.0)
			req["strong"] = clampf(float(req.get("strong", 0.0)) * scale, 0.0, 1.0)
	var sink: Callable = player.get("haptic_sink")
	if sink.is_valid():
		sink.call(req)
		return
	default_output(req, player.get_tree() if player is Node and player.is_inside_tree() else null)


## The default output: the Haptics autoload, else Input.
static func default_output(req: Dictionary, tree: SceneTree) -> void:
	var h: Node = tree.root.get_node_or_null(AUTOLOAD) if tree != null else null
	if req.has("stop"):
		if h != null and h.has_method("stop"):
			h.stop()
		else:
			for d in Input.get_connected_joypads():
				Input.stop_joy_vibration(d)
		return
	if req.has("kind"):
		var kind := String(req.kind).to_lower()
		if h != null and h.has_method("play"):
			var kinds: Dictionary = h.get_script().get_script_constant_map().get("Kind", {}) if h.get_script() else {}
			if kinds.has(kind.to_upper()):
				h.play(kinds[kind.to_upper()])
				return
		var f: Array = KIND_FALLBACK.get(kind, [0.4, 0.4, 60])
		req = {"weak": f[0], "strong": f[1], "ms": f[2]}
	var weak: float = req.get("weak", 0.0)
	var strong: float = req.get("strong", 0.0)
	var ms := int(req.get("ms", 100))
	if h != null and h.has_method("rumble"):
		h.rumble(weak, strong, ms)
		return
	for d in Input.get_connected_joypads():
		Input.start_joy_vibration(d, weak, strong, ms / 1000.0)
	if OS.has_feature("mobile"):
		Input.vibrate_handheld(ms, maxf(weak, strong))


## Drives a continuous rumble from this frame's level. state: a Dictionary the caller keeps
## ({weak, strong, at}); now: seconds (the player's wall clock).
static func drive(player: Object, weak: float, strong: float, state: Dictionary, now: float) -> void:
	var on: bool = state.get("on", false)
	if weak < MIN_LEVEL and strong < MIN_LEVEL:
		if on:
			stop(player, state)
		return
	var lw: float = state.get("weak", 0.0)
	var ls: float = state.get("strong", 0.0)
	var due := not on or now - float(state.get("at", -1e9)) >= REFRESH \
			or absf(weak - lw) > MIN_CHANGE or absf(strong - ls) > MIN_CHANGE
	if not due:
		return
	send(player, {"weak": weak, "strong": strong, "ms": REFRESH_MS})
	state["on"] = true
	state["weak"] = weak
	state["strong"] = strong
	state["at"] = now


static func stop(player: Object, state: Dictionary) -> void:
	if state.get("on", false):
		send(player, {"stop": true})
	state.clear()
