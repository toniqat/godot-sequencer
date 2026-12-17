extends RefCounted
## Test adapter object wrapped around a bound node.

var node: Node
var pose: Variant = null
var seeks := 0
var released := false


func cine_release() -> void:
	released = true
