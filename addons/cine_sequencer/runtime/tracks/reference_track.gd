@tool
class_name CineReferenceTrack
extends CineTransformTrack
## Dense recorded samples (Take Recorder output) played back as plain channels. By default it only
## holds data (ghosts and diff tools read it with sample_all); apply = true also drives the bound
## node's transform from the loc / rot / scale channels.

func wants_adapter() -> bool:
	return false   # the node, not the binding's adapter


@export var apply := false
## Sampler that produced the data ("transform", "camera", a project sampler...).
@export var sampler: StringName = &""


func evaluate(t: float, active: Array, target: Object, ctx: CineContext) -> void:
	if apply:
		super.evaluate(t, active, target, ctx)


## Every channel's value at sequence time t: {channel name: float}.
func sample_all(t: float) -> Dictionary:
	var out := {}
	for a in active_at(t):
		for n in a.section.channels:
			out[n] = a.section.channels[n].sample(a.local_t)
	return out
