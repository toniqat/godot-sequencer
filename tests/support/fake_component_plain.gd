extends Node
## A component that is not @tool and has only the one method the convention asks for.

var count := 0


func _cine_update(_time: float, _delta: float, _snap: bool) -> void:
	count += 1
