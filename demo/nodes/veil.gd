@tool
extends CanvasLayer
## One colour over the whole screen: fades, flashes, black. Key `color` (its alpha: how much it covers).
## A plain node, it knows nothing of the sequencer. @tool: the editor preview shows it.

@export var color := Color(0, 0, 0, 0):
	set(v):
		color = v
		_rect.color = v
		visible = v.a > 0.0

var _rect := ColorRect.new()


func _init() -> void:
	layer = 50
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_rect, false, Node.INTERNAL_MODE_BACK)
	color = color
