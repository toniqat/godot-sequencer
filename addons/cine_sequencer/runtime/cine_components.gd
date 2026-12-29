@tool
class_name CineComponents
extends RefCounted
## The components of one playback (DESIGN_RUNTIME 6.5). A component is a bound node with a method
## `_cine_update(time, delta, snap)`: tracks write its values, then it makes a pose or a place of them.
## CineEvaluator says when (its place in the evaluation order), CinePlayer opens and closes the session.
##
## Optional methods of a component: _cine_begin(), _cine_end(), _cine_capture() -> Variant,
## _cine_restore(state), _cine_order() -> int (default ORDER). No base class, no registration.
##
## A component is only called while its node is in the tree and ready.

## After the values and the animation, before what reads the result (Attach, camera rigs).
const ORDER := 150

## Components in a session: node instance id -> instance id of the CineComponents that drives it.
static var _held: Dictionary = {}

## In the order they are updated. The place of its binding in the evaluation (CineEvaluator.places: binding,
## chain, folders, scope, depth, idx) and: node, order, snap (the next update starts anew), time (the last one
## given), driven (updated in this session), open (_cine_begin was called), state / has_state (captured),
## process / physics (what the node's processing was).
var items: Array = []

var _released := false


static func is_component(node: Object) -> bool:
	return node is Node and node.has_method(&"_cine_update")


## The same for a node whose script does not run here (not @tool, in the editor).
static func script_has(node: Node, method: StringName) -> bool:
	if node.has_method(method):
		return true
	var s := node.get_script() as Script
	while s != null:
		for m in s.get_script_method_list():
			if m.name == method:
				return true
		s = s.get_base_script()
	return false


## False for a script that does not run in the editor.
static func runs_in_editor(node: Node) -> bool:
	var s := node.get_script() as Script
	return s == null or s.is_tool()


## Finds the components among the resolved bindings. Several bindings on one node: the one nearest to the root.
func find(ev: CineEvaluator, ctx: CineContext) -> void:
	for place in _by_node(ev, ctx).values():
		var node: Node = place.node
		if ctx.in_editor and not runs_in_editor(node):
			continue
		if not is_component(node):
			continue
		var holder: Object = instance_from_id(_held[node.get_instance_id()]) if _held.has(node.get_instance_id()) else null
		if holder != null and holder != self:
			push_warning("CineSequencer: '%s' is already driven by another playback" % node.name)
			continue
		_held[node.get_instance_id()] = get_instance_id()
		var c: Dictionary = place
		c.merge({"order": int(node.call(&"_cine_order")) if node.has_method(&"_cine_order") else ORDER,
				"snap": true, "time": 0.0, "driven": false, "open": false, "has_state": false, "state": null,
				"taken": false, "process": false, "physics": false})
		items.append(c)
	_sort()


## Takes in the places of another evaluator of the same session (CinePlayer.reorder).
func move_to(ev: CineEvaluator, ctx: CineContext) -> void:
	var places := _by_node(ev, ctx)
	for c in items:
		if is_instance_valid(c.node) and places.has(c.node):
			c.merge(places[c.node], true)
	_sort()


static func _by_node(ev: CineEvaluator, ctx: CineContext) -> Dictionary:
	var out := {}
	for p in ev.places:
		var node: Variant = ctx.targets.get(p.id)
		if node == null or not is_instance_valid(node):
			continue
		if not out.has(node) or p.depth < out[node].depth:
			var c: Dictionary = p.duplicate()
			c["node"] = node
			out[node] = c
	return out


func _sort() -> void:
	items.sort_custom(func(a, b):
		if a.order != b.order:
			return a.order < b.order
		if a.depth != b.depth:
			return a.depth < b.depth
		return a.idx < b.idx)


## Session start, after the tracks captured: what the components output now, then _cine_begin.
func begin() -> void:
	var ready := items.filter(_reachable)
	for c in ready:
		_capture(c)
	for c in ready:
		_open(c)


func _capture(c: Dictionary) -> void:
	if c.node.has_method(&"_cine_capture") and c.node.has_method(&"_cine_restore"):
		c.state = c.node.call(&"_cine_capture")
		c.has_state = true


func _open(c: Dictionary) -> void:
	c.open = true
	if c.node.has_method(&"_cine_begin"):
		c.node.call(&"_cine_begin")


static func _reachable(c: Dictionary) -> bool:
	return is_instance_valid(c.node) and c.node.is_inside_tree() and c.node.is_node_ready()


## One update. time: of the sequence its binding is in, speed: how fast that runs against the wall clock.
func update(c: Dictionary, time: float, speed: float, ctx: CineContext) -> void:
	if _released:
		return   # an earlier update or event ended the session
	if not _reachable(c):
		c.snap = true
		return
	if not c.open:
		_capture(c)
		_open(c)
	if not c.taken:
		# Not earlier: a node that is not ready yet gets its processing switched on by the engine.
		c.taken = true
		c.process = c.node.is_processing()
		c.physics = c.node.is_physics_processing()
		c.node.set_process(false)
		c.node.set_physics_process(false)
	var snap: bool = c.snap or not ctx.damping_active()
	c.snap = false
	c.time = time
	c.driven = true
	c.node.call(&"_cine_update", time, 0.0 if snap else ctx.dt * absf(speed), snap)


## The next update of every component starts anew (time jumped).
func snap_all() -> void:
	for c in items:
		c.snap = true


## Puts the captured outputs back, before the tracks are restored.
func restore() -> void:
	for i in range(items.size() - 1, -1, -1):
		var c: Dictionary = items[i]
		if c.driven and c.has_state and _reachable(c):
			c.node.call(&"_cine_restore", c.state)


## Session end, after the tracks were restored. last_update: the outputs follow the values the tracks left.
func finish(last_update: bool) -> void:
	_released = true
	for c in items:
		if last_update and c.driven and _reachable(c):
			c.node.call(&"_cine_update", c.time, 0.0, true)
	for c in items:
		if not is_instance_valid(c.node):
			continue
		if c.open and c.node.has_method(&"_cine_end"):
			c.node.call(&"_cine_end")
		if c.taken:
			c.node.set_process(c.process)
			c.node.set_physics_process(c.physics)
	for id in _held.keys():
		if _held[id] == get_instance_id():
			_held.erase(id)
	items.clear()
