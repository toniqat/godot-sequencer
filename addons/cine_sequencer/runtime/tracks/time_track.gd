@tool
class_name CineTimeTrack
extends CineTrack
## Master track, channel "scale" (default 1). scope "sequence": the speed of this sequence's clock
## (the player integrates it). scope "world": the value goes to CinePlayer.time_scale_sink (slow
## motion); ignored in the editor.

@export_enum("sequence", "world") var scope := "sequence"


func channels() -> Array:
	return [{"name": &"scale", "type": CineChannel.ValueType.FLOAT, "default": 1.0}]


func wants_target() -> bool:
	return false


func always_evaluate() -> bool:
	return scope == "world"


func scale_at(t: float) -> float:
	var active := active_at(t)
	if active.is_empty():
		return 1.0
	return mix(active, &"scale", 1.0)


func evaluate(t: float, _active: Array, _target: Object, ctx: CineContext) -> void:
	if scope != "world" or ctx.in_editor or ctx.player == null:
		return
	var sink: Callable = ctx.player.time_scale_sink
	if sink.is_valid():
		sink.call(scale_at(t))
