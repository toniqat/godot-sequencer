@tool
extends RefCounted
## Every edit of a sequence goes through this file (DESIGN_EDITOR 7). No editor API besides the
## undo manager it is given, so the same code runs in the editor (EditorUndoRedoManager, history on
## the sequence resource) and in headless tests (a plain UndoRedo).
##
## Locked and disabled tracks (Rows.is_frozen: the track or a binding above it) are not changed by
## the key and section edits here: their keys, sections and sub tracks stay as they are.
##
## Undo works with snapshots: an edit "touches" each object it is about to change (the stored
## properties are copied), changes the objects directly, then commit() registers one action whose
## do / undo put back the after / before copies. A drag touches once, then on every mouse move
## reverts to the before copies and applies the whole move again; releasing commits one action.
## Editor only, no class_name.

const KeyOps := preload("res://addons/cine_sequencer/editor/key_ops.gd")
const Selection := preload("res://addons/cine_sequencer/editor/selection.gd")
const Rows := preload("res://addons/cine_sequencer/editor/rows.gd")

## Emitted after every change (live drag steps, commit, undo, redo).
signal edited

## EditorUndoRedoManager in the editor, UndoRedo in tests.
var ur: Object
var sequence: CineSequence
## CineSequence -> true while it has changes that are not saved.
var dirty: Dictionary = {}

var _name := ""
var _merge := 0
var _before: Dictionary = {}       # Object -> snapshot
var _order: Array = []             # touched objects in touch order
var _open := false


func _init(undo_redo: Object = null, seq: CineSequence = null) -> void:
	ur = undo_redo
	sequence = seq


# --- transactions ---------------------------------------------------------------------------------

func begin(action_name: String, merge := 0) -> void:
	if _open:
		cancel()
	_name = action_name
	_merge = merge
	_before.clear()
	_order.clear()
	_open = true


func is_open() -> bool:
	return _open


## Records the state of obj before it changes. Call before changing it; once per object is enough.
func touch(obj: Object) -> void:
	if obj == null or _before.has(obj):
		return
	_before[obj] = snapshot(obj)
	_order.append(obj)


## Puts every touched object back to its state at touch time (the transaction stays open).
func revert() -> void:
	for i in range(_order.size() - 1, -1, -1):
		apply_snapshot(_order[i], _before[_order[i]])


## Live change inside an open transaction (drag): tell the preview.
func live() -> void:
	edited.emit()


func cancel() -> void:
	if not _open:
		return
	revert()
	_open = false
	_before.clear()
	_order.clear()
	edited.emit()


## Registers the transaction as one undoable action. Returns false when nothing changed.
func commit() -> bool:
	if not _open:
		return false
	_open = false
	var do_list: Array = []
	var undo_list: Array = []
	var changed := false
	for obj in _order:
		var after := snapshot(obj)
		if not changed and not _same(after, _before[obj]):
			changed = true
		do_list.append([obj, after])
		undo_list.append([obj, _before[obj]])
	undo_list.reverse()
	_before.clear()
	_order.clear()
	if not changed:
		edited.emit()
		return false
	if ur == null:
		_apply_many(do_list)
		return true
	if ur is UndoRedo:
		ur.create_action(_name, _merge)
		ur.add_do_method(_apply_many.bind(do_list))
		ur.add_undo_method(_apply_many.bind(undo_list))
	else:
		# EditorUndoRedoManager: the history follows the sequence resource (an external .tres goes
		# to the global history, apart from the scene's).
		ur.create_action(_name, _merge, sequence)
		ur.add_do_method(self, "_apply_many", do_list)
		ur.add_undo_method(self, "_apply_many", undo_list)
	ur.commit_action()
	return true


func _apply_many(list: Array) -> void:
	if _open:
		# An undo / redo while a drag is open: the drag is dropped first (its views see is_open()
		# false and stop), so the snapshots go on the state they were made for.
		revert()
		_open = false
		_before.clear()
		_order.clear()
	for pair in list:
		if is_instance_valid(pair[0]):
			apply_snapshot(pair[0], pair[1])
	if sequence != null:
		dirty[sequence] = true
	edited.emit()


## Stored properties of a resource, arrays / dictionaries / packed arrays copied (resources inside
## them are shared, they are snapshotted separately when touched).
static func snapshot(obj: Object) -> Dictionary:
	var out := {}
	for p in obj.get_property_list():
		if not (int(p.usage) & PROPERTY_USAGE_STORAGE):
			continue
		var n: String = p.name
		if n == "script" or n.begins_with("resource_") or n.begins_with("metadata/"):
			continue
		out[n] = _copy(obj.get(n))
	return out


static func apply_snapshot(obj: Object, snap: Dictionary) -> void:
	for n in snap:
		obj.set(n, _copy(snap[n]))
	if obj is Resource:
		obj.emit_changed()


static func _copy(v: Variant) -> Variant:
	if v is Array or v is Dictionary:
		return v.duplicate(true)
	if typeof(v) >= TYPE_PACKED_BYTE_ARRAY:
		return v.duplicate()
	return v


## Value comparison, resources by identity: a touched resource is compared by its own snapshot. Not
## var_to_str(): that writes every resource below out as text, the whole sequence for one moved row.
static func _same(a: Variant, b: Variant) -> bool:
	return typeof(a) == typeof(b) and a == b


# --- ids --------------------------------------------------------------------------------------------

func unique_binding_id(base: String) -> StringName:
	var b := base.to_snake_case().replace(" ", "_")
	if b == "":
		b = "binding"
	var used := {}
	for x in sequence.all_bindings():
		used[String(x.id)] = true
	if not used.has(b):
		return StringName(b)
	var n := 2
	while used.has("%s_%d" % [b, n]):
		n += 1
	return StringName("%s_%d" % [b, n])


func unique_marker_name(base := "marker") -> StringName:
	var n := 1
	while sequence.find_marker(StringName("%s%d" % [base, n])) != null:
		n += 1
	return StringName("%s%d" % [base, n])


# --- bindings ------------------------------------------------------------------------------------

## Possess binding for an existing node (path from the lookup root).
func add_possess(node_name: String, path: NodePath) -> CineBinding:
	return add_binding(make_possess(node_name, path))


## The binding of add_possess(), not in the sequence yet.
func make_possess(node_name: String, path: NodePath) -> CineBinding:
	var b := CineBinding.make(unique_binding_id(node_name), CineBinding.Kind.POSSESS)
	b.name = node_name
	b.lookup = {"path": String(path)}
	return b


func add_spawn(scene: PackedScene, base_name: String) -> CineBinding:
	var b := CineBinding.make(unique_binding_id(base_name), CineBinding.Kind.SPAWN)
	b.name = base_name
	b.template = scene
	return add_binding(b)


## An Empty: a spawned bare node of one of CineBinding.EMPTY_CLASSES that groups what is dragged into
## it. A Node3D one gets a Transform track with a key at the start. parent: the Empty it goes in.
func add_empty(node_class := &"Node3D", parent: CineBinding = null) -> CineBinding:
	var b := CineBinding.make(unique_binding_id("empty_node"), CineBinding.Kind.SPAWN)
	b.name = String(b.id).capitalize()
	b.spawn_class = node_class
	if node_class == &"Node3D":
		var tr := CineRegistry.create_track("Transform")
		var sec := CineSection.make(0.0, sequence.length)
		_key_transform_in(sec, 0.0, Transform3D.IDENTITY, ["loc", "rot", "scale"], CineChannel.Interp.CUBIC)
		tr.sections.append(sec)
		b.tracks.append(tr)
	begin("Add Empty Node")
	_append_binding(b, parent)
	sequence.ensure_ids()
	commit()
	return b


## A spawned node of a type the project registered (CineNodeType), with the type's default tracks.
## parent: the Empty it goes in. Null when the type is not registered.
func add_node(type_name: String, parent: CineBinding = null) -> CineBinding:
	var nt := CineRegistry.node_type(type_name)
	if nt == null:
		return null
	var b := CineBinding.make(unique_binding_id(nt.type_name()), CineBinding.Kind.SPAWN)
	b.name = String(b.id).capitalize()
	b.spawn_type = nt.type_name()
	begin("Add %s" % nt.type_name())
	_append_binding(b, parent)
	for d: Dictionary in nt.default_tracks():
		var tr := CineRegistry.create_track(str(d.get("type", "Property")))
		if tr == null:
			continue
		var value: Variant = d.get("value")
		if tr is CinePropertyTrack:
			tr.property = NodePath(str(d.get("property", "")))
			if value != null:
				tr.value_type = typeof(value) if typeof(value) != TYPE_STRING_NAME else TYPE_STRING
			else:
				tr.value_type = int(d.get("value_type", TYPE_FLOAT))
		b.tracks.append(tr)
		_add_default_section(tr)
		if value == null or tr.sections.is_empty():
			continue
		if tr is CineTransformTrack:
			_key_transform_in(tr.sections[0], 0.0, value, ["loc", "rot", "scale"], CineChannel.Interp.CUBIC)
		elif tr is CinePropertyTrack:
			_key_values_in(tr, 0.0, components(value, tr.value_type))
	sequence.ensure_ids()
	commit()
	return b


## Adds a new binding to an Empty or the top level, inside an open transaction.
func _append_binding(b: CineBinding, parent: CineBinding) -> void:
	touch(parent if parent != null else sequence)
	if parent != null:
		parent.children.append(b)
	else:
		sequence.bindings.append(b)


## The Empty a binding is in, null for none.
func empty_of(b: Resource) -> CineBinding:
	if not b is CineBinding:
		return null
	var p: Resource = _binding_list_of(b).get("owner")
	return p if p is CineBinding and p.is_empty_node() else null


## True when b can go in an Empty: a node the sequence spawns (a scene, a camera, another Empty), not
## one that has the Empty in it. Nodes of the scene stay where they are (Attach track instead).
func can_move_to_empty(b: Resource, empty: CineBinding) -> bool:
	if not b is CineBinding or b.kind != CineBinding.Kind.SPAWN or empty == null or not empty.is_empty_node():
		return false
	var up: Resource = empty
	while up is CineBinding:
		if up == b:
			return false
		up = _binding_list_of(up).get("owner")
	return sequence.bindings.has(b) or empty_of(b) != null


## Moves a spawned binding into an Empty, one undo step. Its Transform keys are then relative to it.
## at: the binding there whose place it takes (null: the end).
func move_to_empty(b: CineBinding, empty: CineBinding, at: CineBinding = null) -> void:
	if not can_move_to_empty(b, empty):
		return
	begin("Move into Empty Node")
	var from := _binding_list_of(b)
	touch(from.owner)
	touch(empty)
	var to := empty.children.find(at)
	(from.array as Array).erase(b)
	_leave_folder(b)
	sequence.pins.erase(b)
	if to < 0:
		empty.children.append(b)
	else:
		empty.children.insert(mini(to, empty.children.size()), b)
	commit()


func add_binding(b: CineBinding, parent: CineBinding = null) -> CineBinding:
	begin("Add binding '%s'" % b.name)
	if parent != null:
		touch(parent)
		parent.children.append(b)
	else:
		touch(sequence)
		sequence.bindings.append(b)
	commit()
	return b


## A spawned CineCamera at xf (relative to the origin) with a cut from t (DESIGN_EDITOR 4).
func add_camera(t: float, xf: Transform3D, fov := 50.0) -> CineBinding:
	begin("Add camera")
	touch(sequence)
	var b := CineBinding.make(unique_binding_id("cam"), CineBinding.Kind.SPAWN)
	b.spawn_class = &"CineCamera"
	sequence.bindings.append(b)
	var tr := CineRegistry.create_track("Transform") as CineTransformTrack
	b.tracks.append(tr)
	var sec := CineSection.make(0.0, sequence.length)
	tr.sections.append(sec)
	_key_transform_in(sec, 0.0, xf, ["loc", "rot"], CineChannel.Interp.CUBIC)
	var fov_tr := CineRegistry.create_track("Property") as CinePropertyTrack
	fov_tr.property = NodePath("fov")
	fov_tr.value_type = TYPE_FLOAT
	var fs := CineSection.make(0.0, sequence.length)
	fs.ensure_channel(&"value").add_key(0.0, fov, CineChannel.Interp.CUBIC)
	fov_tr.sections.append(fs)
	b.tracks.append(fov_tr)
	var cuts := sequence.find_master("Camera Cut")
	if cuts == null:
		cuts = CineRegistry.create_track("Camera Cut")
		sequence.master_tracks.append(cuts)
	touch(cuts)
	for s in cuts.sections:
		if s != null and s.start < t and s.end > t:
			touch(s)
			s.end = t
	var cut := CineSection.make(t, sequence.length)
	cut.params = {"camera": b.id}
	for s in cuts.sections:
		if s != null and s.start > t:
			cut.end = minf(cut.end, s.start)
	cuts.sections.append(cut)
	sequence.ensure_ids()
	commit()
	return b


func remove_binding(b: CineBinding) -> void:
	begin("Delete binding '%s'" % b.name)
	var list := _binding_list_of(b)
	if not list.is_empty():
		touch(list.owner)
		list.array.erase(b)
		_leave_folder(b)
	commit()


## Moves a binding up (-1) or down (+1) among its siblings.
func move_binding(b: CineBinding, delta: int) -> void:
	var list := _binding_list_of(b)
	if list.is_empty():
		return
	var arr: Array = list.array
	var i := arr.find(b)
	var j := clampi(i + delta, 0, arr.size() - 1)
	if i == j:
		return
	begin("Move binding")
	touch(list.owner)
	arr.remove_at(i)
	arr.insert(j, b)
	commit()


## {owner: Resource holding the array, array: Array} for a binding.
func _binding_list_of(b: CineBinding) -> Dictionary:
	if sequence.bindings.has(b):
		return {"owner": sequence, "array": sequence.bindings}
	for p in sequence.all_bindings():
		if p.children.has(b):
			return {"owner": p, "array": p.children}
	return {}


## Renames a binding or folder (name), a track (display_name) or a marker (name).
func rename(obj: Resource, new_name: String) -> void:
	begin("Rename")
	touch(obj)
	if obj is CineBinding or obj is CineFolder:
		obj.name = new_name
	elif obj is CineTrack:
		obj.display_name = new_name
	elif obj is CineMarker:
		obj.name = StringName(new_name)
	commit()


func set_props(obj: Object, props: Dictionary, action_name := "Edit", merge := 0) -> void:
	begin(action_name, merge)
	touch(obj)
	for k in props:
		obj.set(k, props[k])
	commit()


## Live change inside an open transaction (a drag of the playback range handles): reverts to the
## state at begin(), then sets props on obj. commit() makes it one action.
func set_props_live(obj: Object, props: Dictionary) -> void:
	revert()
	touch(obj)
	for k in props:
		obj.set(k, props[k])
	live()


# --- lock / enable / pin --------------------------------------------------------------------------

## True when the keys and sections of a track cannot change (locked or disabled, itself or above).
func frozen(tr: CineTrack) -> bool:
	return Rows.is_frozen(sequence, tr)


## True when a binding (or a binding / folder above it) is locked or disabled: no track is added to it by keying.
func binding_frozen(b: CineBinding) -> bool:
	if b == null:
		return false
	var chain := Rows.chain_of(b, Rows.parent_map(sequence))
	chain.append(b)
	for x in chain:
		if x.locked or not x.enabled:
			return true
	return false


func _free_keys(keys: Array) -> Array:
	return keys.filter(func(k): return not frozen(k.track))


func _free_sections(secs: Array) -> Array:
	return secs.filter(func(x): return not frozen(track_of_section(x)))


## Pins a binding, track or folder to the top of the outliner, or unpins it.
func set_pinned(obj: Resource, on: bool) -> void:
	if sequence.pins.has(obj) == on:
		return
	begin("Pin" if on else "Unpin")
	touch(sequence)
	if on:
		sequence.pins.append(obj)
	else:
		sequence.pins.erase(obj)
	commit()


## Moves a pinned object to the place of another pinned object (drag in the pinned block).
func move_pin(obj: Resource, to: Resource) -> void:
	var i := sequence.pins.find(obj)
	var j := sequence.pins.find(to)
	if i < 0 or j < 0 or i == j:
		return
	begin("Move pin")
	touch(sequence)
	sequence.pins.remove_at(i)
	sequence.pins.insert(j, obj)
	commit()


# --- tracks ----------------------------------------------------------------------------------------

## Adds a track of a registered type to a binding (or a master track when binding is null).
## Tracks with numeric channels and event tracks get a section over the whole sequence.
## opts: property (NodePath), value_type (Variant.Type) for Property tracks.
func add_track(binding: CineBinding, type_name: String, opts := {}) -> CineTrack:
	var tr := CineRegistry.create_track(type_name)
	if tr == null:
		return null
	if tr is CinePropertyTrack:
		tr.property = NodePath(str(opts.get("property", "")))
		tr.value_type = int(opts.get("value_type", TYPE_FLOAT))
		# "color:a": a Color track on the whole property (r, g, b, a rows, gradient bar).
		var cc := CinePropertyTrack.color_component(String(tr.property))
		if not cc.is_empty() and tr.value_type == TYPE_FLOAT:
			tr.property = NodePath(cc[0])
			tr.value_type = TYPE_COLOR
	if tr is CineAnimPlayerTrack:
		tr.blend = true   # overlapping clips mix; off in files from before (RUNTIME 3.10)
	begin("Add %s track" % type_name)
	if binding != null:
		touch(binding)
		binding.tracks.append(tr)
	else:
		touch(sequence)
		sequence.master_tracks.append(tr)
	_add_default_section(tr)
	sequence.ensure_ids()
	commit()
	return tr


## The section a new track starts with: over the whole sequence, for a track with channels and an
## event or Animation Tree track. A Shake section is one hit: that track starts empty (Enter adds one at the playhead).
func _add_default_section(tr: CineTrack) -> void:
	if (tr.channels().is_empty() and not tr is CineEventTrack and not tr is CineAnimTreeTrack) or tr is CineShakeTrack:
		return
	var s := CineSection.make(0.0, sequence.length)
	var defaults: Dictionary = CineRegistry.track_info(tr.type_name()).get("section_defaults", {}).duplicate(true)
	for k in defaults:
		if k in s:
			s.set(k, defaults[k])
		else:
			s.params[k] = defaults[k]
	tr.sections.append(s)


func remove_track(tr: CineTrack) -> void:
	var owner := owner_of_track(tr)
	if owner == null:
		return
	begin("Delete track")
	touch(owner)
	if owner is CineBinding:
		owner.tracks.erase(tr)
	else:
		sequence.master_tracks.erase(tr)
		_leave_folder(tr)
	commit()


func move_track(tr: CineTrack, delta: int) -> void:
	var owner := owner_of_track(tr)
	if owner == null:
		return
	var arr: Array = owner.tracks if owner is CineBinding else sequence.master_tracks
	var i := arr.find(tr)
	var j := clampi(i + delta, 0, arr.size() - 1)
	if i == j:
		return
	begin("Move track")
	touch(owner)
	arr.remove_at(i)
	arr.insert(j, tr)
	commit()


## Adds a sub track (a section row) to a laned track.
func add_lane(tr: CineTrack) -> void:
	if frozen(tr):
		return
	begin("Add sub track")
	touch(tr)
	tr.settings["lanes"] = Rows.lane_count(tr) + 1
	commit()


## Removes a sub track with its clips; the ones below move up. The last one stays, its clips cleared.
func remove_lane(tr: CineTrack, lane: int) -> void:
	if frozen(tr):
		return
	var count := Rows.lane_count(tr)
	# The last sub track stays: only its clips go.
	begin("Delete sub track" if count > 1 else "Clear sub track")
	touch(tr)
	for s in tr.sections.duplicate():
		if s == null:
			continue
		if s.row == lane:
			tr.sections.erase(s)
		elif s.row > lane and count > 1:
			touch(s)
			s.row -= 1
	tr.settings["lanes"] = maxi(1, count - 1)
	if not tr.row_conditions.is_empty():
		# Row conditions follow their rows; the deleted row's goes (a cleared last row keeps it).
		var rc := {}
		for k in tr.row_conditions:
			var row := int(k)
			if count > 1 and row == lane:
				continue
			rc[row - 1 if count > 1 and row > lane else row] = tr.row_conditions[k]
		tr.row_conditions = rc
	if tr.settings.has("lane_names") and count > 1:
		var names := {}
		for k in tr.settings.lane_names:
			if int(k) != lane:
				names[int(k) - 1 if int(k) > lane else int(k)] = tr.settings.lane_names[k]
		tr.settings["lane_names"] = names
	commit()


## Names a sub track ("" or its default name: the default again).
func rename_lane(tr: CineTrack, lane: int, new_name: String) -> void:
	begin("Rename")
	touch(tr)
	var names: Dictionary = tr.settings.get("lane_names", {}).duplicate()
	names.erase(lane)
	if new_name != "" and new_name != "Track %d" % (lane + 1):
		names[lane] = new_name
	if names.is_empty():
		tr.settings.erase("lane_names")
	else:
		tr.settings["lane_names"] = names
	commit()


## Condition of a track or a section (RUNTIME 4.9, CineCondition; {} clears it). One undo step.
func set_condition(obj: Resource, cond: Dictionary) -> void:
	if (obj is CineTrack and frozen(obj)) or (obj is CineSection and frozen(track_of_section(obj))):
		return
	set_props(obj, {"condition": cond.duplicate(true)}, "Clear condition" if CineCondition.is_empty(cond) else "Condition")


## Condition of a track row (the sections with that row; {} clears it). One undo step.
func set_row_condition(tr: CineTrack, row: int, cond: Dictionary) -> void:
	if frozen(tr):
		return
	var rc := tr.row_conditions.duplicate(true)
	rc.erase(str(row))
	rc.erase(row)
	if not CineCondition.is_empty(cond):
		rc[row] = cond.duplicate(true)
	set_props(tr, {"row_conditions": rc}, "Row condition")


## The binding holding a track, the sequence for master tracks, null when not in the sequence.
# --- copy tracks / bindings (stage 8) ----------------------------------------------------------------

## A section with its own channels, items and params (a Sub section's child sequence stays shared).
static func copy_section(sec: CineSection) -> CineSection:
	var n: CineSection = sec.duplicate()
	n.channels = {}
	for k in sec.channels:
		var c: CineChannel = sec.channels[k]
		if c != null:
			n.channels[k] = _copy_channel(c)
	n.items = sec.items.duplicate(true)
	n.params = sec.params.duplicate(true)
	n.condition = sec.condition.duplicate(true)
	return n


## A track with copies of its sections and no id (ensure_ids gives it one where it is added).
static func copy_track(tr: CineTrack) -> CineTrack:
	var n: CineTrack = tr.duplicate()
	n.id = &""
	var secs: Array[CineSection] = []
	for sec in tr.sections:
		if sec != null:
			secs.append(copy_section(sec))
	n.sections = secs
	n.settings = tr.settings.duplicate(true)
	n.condition = tr.condition.duplicate(true)
	n.row_conditions = tr.row_conditions.duplicate(true)
	n.removed_channels = tr.removed_channels.duplicate()
	n.set("_extra", (tr.get("_extra") as Dictionary).duplicate(true))
	return n


## True when a track of this type may sit on a binding (binding true) or on the master (false).
static func track_fits(tr: CineTrack, on_binding: bool) -> bool:
	var info := CineRegistry.track_info(tr.type_name())
	if on_binding:
		return not bool(info.get("master", false))
	return bool(info.get("master", false)) or bool(info.get("master_ok", false)) or not tr.wants_target()


## Duplicates a track next to itself (same owner, colour label copied). Returns the copy.
func duplicate_track(tr: CineTrack) -> CineTrack:
	var owner := owner_of_track(tr)
	if owner == null:
		return null
	var arr: Array = owner.tracks if owner is CineBinding else sequence.master_tracks
	var n := copy_track(tr)
	begin("Duplicate track")
	touch(owner)
	touch(sequence)
	arr.insert(arr.find(tr) + 1, n)
	_join_folder(n, folder_of(tr))
	sequence.ensure_ids()
	_copy_label(tr.id, n.id)
	commit()
	return n


## Pastes copied tracks (copy_track results) onto a binding, or the master when binding is null.
## Types that do not fit there are skipped. Returns the pasted tracks.
func paste_tracks(clip: Array, binding: CineBinding) -> Array:
	var out: Array = []
	begin("Paste tracks")
	touch(binding if binding != null else sequence)
	touch(sequence)
	for tr in clip:
		if not tr is CineTrack or not track_fits(tr, binding != null):
			continue
		var n := copy_track(tr)
		if binding != null:
			binding.tracks.append(n)
		else:
			sequence.master_tracks.append(n)
		out.append(n)
	sequence.ensure_ids()
	commit()
	return out


## A binding with copies of its tracks and child bindings. new_id: Callable(old CineBinding) ->
## StringName for the copy and each child; ids: filled old id -> new id.
static func copy_binding(b: CineBinding, new_id: Callable, ids: Dictionary) -> CineBinding:
	var n: CineBinding = b.duplicate()
	n.id = new_id.call(b)
	ids[b.id] = n.id
	n.lookup = b.lookup.duplicate(true)
	var trs: Array[CineTrack] = []
	for tr in b.tracks:
		if tr != null:
			trs.append(copy_track(tr))
	n.tracks = trs
	var kids: Array[CineBinding] = []
	for c in b.children:
		if c != null:
			kids.append(copy_binding(c, new_id, ids))
	n.children = kids
	return n


## Duplicates a binding with its tracks and child bindings next to itself (new ids, same folder,
## colour labels copied). Tracks that name other bindings keep those names. Returns the copy.
func duplicate_binding(b: CineBinding) -> CineBinding:
	var where := _binding_list_of(b)
	if where.is_empty():
		return null
	var used := {}
	for x in sequence.all_bindings():
		used[String(x.id)] = true
	var new_id := func(old: CineBinding) -> StringName:
		var base := String(old.id)
		var k := 2
		while used.has("%s_%d" % [base, k]):
			k += 1
		used["%s_%d" % [base, k]] = true
		return StringName("%s_%d" % [base, k])
	var ids := {}
	var old_tracks: Array = []
	_tracks_below(b, old_tracks)
	var n := copy_binding(b, new_id, ids)
	if n.name != "":
		n.name = "%s copy" % n.name
	var new_tracks: Array = []
	_tracks_below(n, new_tracks)
	begin("Duplicate binding")
	touch(where.owner)
	touch(sequence)
	var arr: Array = where.array
	arr.insert(arr.find(b) + 1, n)
	sequence.ensure_ids()
	for old in ids:
		_copy_label(old, ids[old])
	for i in old_tracks.size():
		_copy_label(old_tracks[i].id, new_tracks[i].id)
	_join_folder(n, folder_of(b))
	commit()
	return n


## Gives `to` the colour label of `from` (inside an open transaction that touched the sequence).
func _copy_label(from: StringName, to: StringName) -> void:
	if sequence.labels.has(from):
		var l: Dictionary = sequence.labels.duplicate()
		l[to] = l[from]
		sequence.labels = l


func owner_of_track(tr: CineTrack) -> Resource:
	if sequence.master_tracks.has(tr):
		return sequence
	for b in sequence.all_bindings():
		if b.tracks.has(tr):
			return b
	return null


func binding_of_track(tr: CineTrack) -> CineBinding:
	var o := owner_of_track(tr)
	return o as CineBinding


func track_of_section(s: CineSection) -> CineTrack:
	for b in sequence.all_bindings():
		for t in b.tracks:
			if t != null and t.sections.has(s):
				return t
	for t in sequence.master_tracks:
		if t != null and t.sections.has(s):
			return t
	return null


# --- sections --------------------------------------------------------------------------------------

## A new section from t: until the next section on the same row or 2 s, within the sequence.
## opts: section properties (ease_in...) and, for any other name, section params.
func add_section(tr: CineTrack, t: float, row := 0, length := 2.0, opts := {}) -> CineSection:
	if frozen(tr):
		return null
	if tr is CineCameraCutTrack:
		row = 0   # one row (rows.gd is_single)
	var end := minf(t + length, sequence.length)
	for s in tr.sections:
		if s != null and s.row == row and s.start > t + 1e-6:
			end = minf(end, s.start)
	if end <= t + 1e-6:
		end = minf(t + length, sequence.length) if t < sequence.length else t + length
	var sec := CineSection.make(t, end)
	sec.row = row
	if tr is CineCameraCutTrack:
		var cams := camera_bindings()
		if not cams.is_empty():
			sec.params = {"camera": cams[0].id}
	for k in opts:
		if k in sec:
			sec.set(k, opts[k])
		else:
			sec.params[k] = opts[k]
	sec.ease_in = minf(sec.ease_in, sec.length())
	begin("Add section")
	touch(tr)
	tr.sections.append(sec)
	commit()
	return sec


## A cut at t to a camera binding (null: none yet), one undo step: the cut playing there ends at t, the
## new one takes the rest of it, else it runs to the next cut or the end. A binding that is not in the
## sequence yet is added. Null when a cut starts at t already or the track is locked.
func add_cut(tr: CineTrack, t: float, cam: CineBinding = null) -> CineSection:
	if frozen(tr):
		return null
	var end := maxf(sequence.length, t + 1.0 / maxi(sequence.fps, 1))
	var under: CineSection = null
	for s in tr.sections:
		if s == null:
			continue
		if absf(s.start - t) < 1e-4:
			return null
		if s.start > t:
			end = minf(end, s.start)
		elif s.end > t + 1e-4:
			under = s if under == null or s.start > under.start else under
	begin("Add camera cut")
	touch(tr)
	_add_missing(cam)
	if under != null:
		touch(under)
		end = minf(end, under.end)
		under.end = t
	var cut := CineSection.make(t, end)
	cut.params = {"camera": cam.id if cam != null else &""}
	tr.sections.append(cut)
	commit()
	return cut


## Points a cut at a camera binding (added to the sequence when it is not in it), one undo step.
func set_cut_camera(s: CineSection, cam: CineBinding) -> void:
	if frozen(track_of_section(s)):
		return
	begin("Cut camera")
	touch(s)
	_add_missing(cam)
	s.params["camera"] = cam.id
	commit()


func _add_missing(b: CineBinding) -> void:
	if b != null and not sequence.all_bindings().has(b):
		touch(sequence)
		sequence.bindings.append(b)


func camera_bindings() -> Array:
	var out: Array = []
	if sequence == null:
		return out
	for b in sequence.all_bindings():
		if b.spawn_class == &"CineCamera" or (b.template != null and b.template.can_instantiate()
				and b.template.get_state().get_node_type(0) in [&"Camera3D", &"CineCamera"]):
			out.append(b)
	return out


## Moves sections by dt seconds and drow rows (live inside an open transaction).
func move_sections_live(secs: Array, dt: float, drow := 0) -> void:
	secs = _free_sections(secs)
	for s in secs:
		touch(s)
		var tr := track_of_section(s)
		if tr != null:
			touch(tr)
	var fades := _clip_fades(secs)
	for s in secs:
		s.start += dt
		s.end += dt
		var tr := track_of_section(s)
		# The Camera Cut track is one row: its cuts stay on it.
		s.row = 0 if tr is CineCameraCutTrack else maxi(0, s.row + drow)
	_fit_clip_fades(fades)
	live()


## For a move or resize inside an open transaction, before it: puts the touched objects back to where the drag
## began and returns how far each clip of the sections' tracks reaches into the one before it: {track: {clip:
## seconds}}. Only for Animation Player tracks that mix (RUNTIME 3.10).
func _clip_fades(secs: Array) -> Dictionary:
	var out := {}
	for s in secs:
		var tr := track_of_section(s) as CineAnimPlayerTrack
		if tr != null and tr.blend and not out.has(tr):
			out[tr] = {}
			for x in tr.sections:
				touch(x)
	revert()
	for tr in out:
		out[tr] = _overlaps(tr)
	return out


## After it: a clip whose overlap changed fades in over just that.
func _fit_clip_fades(before: Dictionary) -> void:
	for tr in before:
		var now := _overlaps(tr)
		for s: CineSection in now:
			if absf(now[s] - before[tr].get(s, 0.0)) > 1e-6:
				s.ease_in = now[s]


## {section: how far it reaches into the one that starts before it in its row}. A clip inside another: 0.
static func _overlaps(tr: CineTrack) -> Dictionary:
	var list := tr.sections.filter(func(s): return s != null)
	list.sort_custom(func(a, b): return a.start < b.start)
	var out := {}
	var last := {}   # row -> the section that ends last so far
	for s: CineSection in list:
		var prev: CineSection = last.get(s.row)
		out[s] = maxf(prev.end - s.start, 0.0) if prev != null and s.end > prev.end else 0.0
		if prev == null or s.end > prev.end:
			last[s.row] = s
	return out


## Changes the start of a section keeping its content in place (clip_in follows), or its end.
func resize_section_live(s: CineSection, edge: int, new_t: float) -> void:
	if frozen(track_of_section(s)):
		return
	touch(s)
	var fades := _clip_fades([s])
	if edge < 0:
		new_t = minf(new_t, s.end - 1e-3)
		s.clip_in += (new_t - s.start) * s.rate
		s.start = new_t
	else:
		s.end = maxf(new_t, s.start + 1e-3)
	s.ease_in = minf(s.ease_in, s.length())
	s.ease_out = minf(s.ease_out, s.length())
	_fit_clip_fades(fades)
	live()


## Ctrl + drag of a section edge (UX review A6): moves the edge to new_t and changes rate so the
## content stretches with it (the local times at both edges stay, clip_in too). Ease lengths scale
## with the section. At least one frame long.
func scale_section_live(s: CineSection, edge: int, new_t: float) -> void:
	if frozen(track_of_section(s)):
		return
	touch(s)
	revert()
	var old_len := s.length()
	var frame := 1.0 / float(maxi(sequence.fps, 1))
	if old_len <= 0.0:
		live()
		return
	if edge < 0:
		s.start = minf(new_t, s.end - frame)
	else:
		s.end = maxf(new_t, s.start + frame)
	var f := s.length() / old_len
	s.rate /= f
	s.ease_in = minf(s.ease_in * f, s.length())
	s.ease_out = minf(s.ease_out * f, s.length())
	live()


## Alt + drag of a section body (UX review E8, slip): the content moves by dt seconds under edges
## that stay (clip_in changes; a key at local time u shows dt later).
func slip_section_live(s: CineSection, dt: float) -> void:
	if frozen(track_of_section(s)):
		return
	touch(s)
	revert()
	s.clip_in -= dt * s.rate
	live()


## Sets ease_in (edge < 0) or ease_out (edge > 0) of a section from a time (live). On a camera
## cut the same drag sets the cut's blend (blend_param).
func ease_section_live(s: CineSection, edge: int, at_t: float) -> void:
	if frozen(track_of_section(s)):
		return
	touch(s)
	revert()
	var tr := track_of_section(s)
	if tr is CineCameraCutTrack:
		var param := blend_param(tr, s, edge)
		if param != "":
			var v := at_t - s.start if edge < 0 else s.end - at_t
			s.params[param] = clampf(v, 0.0, s.length())
		live()
		return
	if edge < 0:
		s.ease_in = clampf(at_t - s.start, 0.0, s.length())
	else:
		s.ease_out = clampf(s.end - at_t, 0.0, s.length())
	live()


# --- blend handles (the top corners of a section) ----------------------------------------------------

## Camera cut blending is edited with the corner handles only after it is switched on for the cut
## (context menu), or when the cut already has a blend.
static func cut_blending(s: CineSection) -> bool:
	if s.params.get("blending", false):
		return true
	for n in ["blend_in", "from_game", "blend_out"]:
		if float(s.params.get(n, 0.0)) > 0.0:
			return true
	return false


## The cut param a corner of a cut section edits: the left one blends in from the cut before it
## (blend_in; from_game on the first cut), the right one blends out to the game camera on the
## last cut (blend_out). "" when that corner has no blend.
static func blend_param(tr: CineTrack, s: CineSection, edge: int) -> String:
	var first := true
	var last := true
	for o in tr.sections:
		if o == null or o == s:
			continue
		if o.start < s.start:
			first = false
		if o.start >= s.start:
			last = false
	if edge < 0:
		return "from_game" if first else "blend_in"
	return "blend_out" if last else ""


## True when dragging that top corner of a section sets a blend.
static func can_blend(tr: CineTrack, s: CineSection, edge: int) -> bool:
	if tr is CineCameraCutTrack:
		return cut_blending(s) and blend_param(tr, s, edge) != ""
	return true


## Blend length in seconds at the start (edge < 0) or end of a section, as drawn in the timeline.
static func blend_len(tr: CineTrack, s: CineSection, edge: int) -> float:
	if tr is CineCameraCutTrack:
		var param := blend_param(tr, s, edge)
		return clampf(float(s.params.get(param, 0.0)), 0.0, s.length()) if param != "" else 0.0
	return s.ease_in if edge < 0 else s.ease_out


## Switches the corner blend handles of a camera cut on, or off (which also removes its blends).
func set_cut_blending(s: CineSection, on: bool) -> void:
	if frozen(track_of_section(s)):
		return
	begin("Cut blending")
	touch(s)
	s.params["blending"] = on
	if not on:
		for n in ["blend_in", "from_game", "blend_out"]:
			s.params.erase(n)
	commit()


## Replaces a section of item keys with clips, one per key (the track handler's to_clips).
## Returns the clips, [] when the track has no such conversion.
func convert_to_clips(tr: CineTrack, s: CineSection) -> Array:
	if frozen(tr):
		return []
	var h := tr.handler()
	var clips: Array = h.to_clips(tr, s) if h != null else []
	if clips.is_empty():
		return clips
	begin("Convert keys to clips")
	touch(tr)
	var i := tr.sections.find(s)
	tr.sections.remove_at(i)
	for c in clips:
		tr.sections.insert(i, c)
		i += 1
	commit()
	return clips


# --- opening ------------------------------------------------------------------------------------------

## Brings a sequence up to date when the editor opens it, without an undo step: track types saved
## under a former name get the registered one, and a Property track on one component of a colour
## ("color:a") becomes a Color track on the whole property (same result, see
## CinePropertyTrack.color_component). Returns how many tracks changed.
static func upgrade(seq: CineSequence) -> int:
	var n := _upgrade_tracks(seq.master_tracks)
	for b in seq.all_bindings():
		n += _upgrade_tracks(b.tracks)
	return n


static func _upgrade_tracks(tracks: Array) -> int:
	var n := 0
	for tr in tracks.duplicate():
		if tr == null:
			continue
		if tr.type != "" and CineRegistry.canonical_track_name(tr.type) != tr.type:
			tr.type = CineRegistry.canonical_track_name(tr.type)
			n += 1
		if not (tr is CinePropertyTrack and tr.value_type == TYPE_FLOAT):
			continue
		var cc := CinePropertyTrack.color_component(String(tr.property))
		if cc.is_empty():
			continue
		var comp := StringName(cc[1])
		var whole: CinePropertyTrack = null
		for o in tracks:
			if o is CinePropertyTrack and o != tr and o.value_type == TYPE_COLOR and String(o.property) == cc[0]:
				whole = o
		if whole == null:
			tr.property = NodePath(cc[0])
			tr.value_type = TYPE_COLOR
			for s in tr.sections:
				if s != null and s.channels.has(&"value"):
					s.channels[comp] = s.channels[&"value"]
					s.channels.erase(&"value")
			n += 1
		elif _same_sections(whole, tr, comp):
			# Another component of the same colour: one more channel of the Color track.
			for i in tr.sections.size():
				if tr.sections[i].channels.has(&"value"):
					whole.sections[i].channels[comp] = tr.sections[i].channels[&"value"]
			tracks.erase(tr)
			n += 1
	return n


## True when b's sections line up with a's and a does not have the channel yet.
static func _same_sections(a: CineTrack, b: CineTrack, channel: StringName) -> bool:
	if a.sections.size() != b.sections.size():
		return false
	for i in a.sections.size():
		var x: CineSection = a.sections[i]
		var y: CineSection = b.sections[i]
		if x == null or y == null or x.channels.has(channel):
			return false
		for p in ["start", "end", "clip_in", "rate", "row", "blend", "pre", "post", "ease_in", "ease_out"]:
			if x.get(p) != y.get(p):
				return false
	return true


## Section to put a key in at sequence time t: the active one on the lowest row, else the closest
## section stretched to reach t, else a new one over the whole sequence. Touches what it changes.
func section_for_key(tr: CineTrack, t: float) -> CineSection:
	var best: CineSection = null
	for s in tr.sections:
		if s != null and t >= s.start - 1e-6 and t <= s.end + 1e-6:
			if best == null or s.row < best.row:
				best = s
	if best != null:
		return best
	var dist := INF
	for s in tr.sections:
		if s == null:
			continue
		var d := minf(absf(t - s.start), absf(t - s.end))
		if d < dist:
			dist = d
			best = s
	if best != null:
		touch(best)
		if t < best.start:
			best.clip_in -= (best.start - t) * best.rate
			best.start = t
		else:
			best.end = t
		return best
	touch(tr)
	best = CineSection.make(0.0, maxf(sequence.length, t))
	tr.sections.append(best)
	return best


# --- channels ---------------------------------------------------------------------------------------

## Removes channels from a track (removed: true; their keys in every section are deleted) or adds
## them back (no keys). One undo step.
func set_channels_removed(tr: CineTrack, names: Array, removed: bool) -> void:
	if frozen(tr) or names.is_empty():
		return
	begin("Remove channel" if removed else "Add channel")
	touch(tr)
	var list := tr.removed_channels.duplicate()
	for n in names:
		var sn := String(n)
		if removed:
			if not list.has(sn):
				list.append(sn)
			for s in tr.sections:
				if s != null and s.channels.has(StringName(n)):
					touch(s)
					s.channels.erase(StringName(n))
		else:
			var i := list.find(sn)
			if i >= 0:
				list.remove_at(i)
	tr.removed_channels = list
	commit()


# --- keys ------------------------------------------------------------------------------------------

## Sets channel values at sequence time t on a track (creating the section and channels as
## needed). values: channel name -> float / bool / int / String.
func key_values(tr: CineTrack, t: float, values: Dictionary, interp := -1, merge := 0) -> CineSection:
	if frozen(tr):
		return null
	begin("Set key", merge)
	var s := _key_values_in(tr, t, values, interp)
	commit()
	return s


## key_values() inside an open transaction, live (a drag on the outliner's value field): back to
## the state at drag start, then the keys set.
func key_values_live(tr: CineTrack, t: float, values: Dictionary) -> void:
	if frozen(tr):
		return
	touch(tr)
	revert()
	_key_values_in(tr, t, values)
	live()


func _key_values_in(tr: CineTrack, t: float, values: Dictionary, interp := -1) -> CineSection:
	touch(tr)
	var s := section_for_key(tr, t)
	touch(s)
	var lt := s.local_time(t)
	var decl := {}
	for c in tr.channels():
		decl[StringName(c.name)] = c
	for n in values:
		var name := StringName(n)
		if tr.removed_channels.has(String(name)):
			continue   # removed by the user: not keyed
		var info: Dictionary = decl.get(name, {})
		var c: CineChannel = s.channels.get(name)
		if c == null:
			c = CineChannel.make(info.get("type", CineChannel.ValueType.FLOAT), float(info.get("default", 0.0)))
			s.channels[name] = c
		touch(c)
		var mode := interp
		var existing := KeyOps.find_key(c, lt)
		if mode < 0:
			mode = c.interps[existing] if existing >= 0 else CineChannel.Interp.CUBIC
		var e := c.eases[existing] if existing >= 0 else ""
		c.add_key(lt, values[n], mode, e)
	return s


## Keys a property of a bound object on its Property track (created when missing).
## merge: UndoRedo.MERGE_ENDS for continuous keying (auto key while dragging).
func key_property(binding: CineBinding, path: String, value: Variant, t: float, merge := 0) -> CinePropertyTrack:
	var tr := find_property_track(binding, path)
	var only := &""
	if tr == null and value is float:
		# One component of a colour ("color:a"): that channel of the Color track on the property.
		var cc := CinePropertyTrack.color_component(path)
		if not cc.is_empty():
			path = cc[0]
			only = StringName(cc[1])
			tr = find_property_track(binding, path)
	if (tr != null and frozen(tr)) or (tr == null and binding_frozen(binding)):
		return tr
	begin("Key %s" % path, merge)
	if tr == null and only != &"":
		tr = CineRegistry.create_track("Property") as CinePropertyTrack
		tr.property = NodePath(path)
		tr.value_type = TYPE_COLOR
		touch(binding)
		binding.tracks.append(tr)
		sequence.ensure_ids()
	if only != &"":
		_key_values_in(tr, t, {only: value})
		commit()
		return tr
	if tr == null:
		tr = CineRegistry.create_track("Property") as CinePropertyTrack
		tr.property = NodePath(path)
		tr.value_type = typeof(value) if typeof(value) != TYPE_STRING_NAME else TYPE_STRING
		touch(binding)
		binding.tracks.append(tr)
		sequence.ensure_ids()
	_key_values_in(tr, t, components(value, tr.value_type))
	commit()
	return tr


func find_property_track(binding: CineBinding, path: String) -> CinePropertyTrack:
	for tr in binding.tracks:
		if tr is CinePropertyTrack and String(tr.property) == path:
			return tr
	return null


## Channel values of a property value (CinePropertyTrack channel names).
static func components(value: Variant, type: int) -> Dictionary:
	match type:
		TYPE_VECTOR2:
			return {&"x": value.x, &"y": value.y}
		TYPE_VECTOR3:
			return {&"x": value.x, &"y": value.y, &"z": value.z}
		TYPE_VECTOR4, TYPE_QUATERNION:
			return {&"x": value.x, &"y": value.y, &"z": value.z, &"w": value.w}
		TYPE_COLOR:
			return {&"r": value.r, &"g": value.g, &"b": value.b, &"a": value.a}
		TYPE_STRING_NAME:
			return {&"value": String(value)}
	return {&"value": value}


## Keys a transform (relative to the origin) on the binding's Transform track. parts: any of
## "loc", "rot", "scale". Rotation keys stay continuous with the curve (no 360 degree flips).
func key_transform(binding: CineBinding, xf: Transform3D, t: float, parts := ["loc", "rot", "scale"],
		merge := 0) -> CineTransformTrack:
	var tr := binding.find_track("Transform") as CineTransformTrack
	if (tr != null and frozen(tr)) or (tr == null and binding_frozen(binding)):
		return tr
	begin("Key transform", merge)
	if tr == null:
		tr = CineRegistry.create_track("Transform") as CineTransformTrack
		touch(binding)
		binding.tracks.append(tr)
		sequence.ensure_ids()
	touch(tr)
	var s := section_for_key(tr, t)
	touch(s)
	_key_transform_in(s, s.local_time(t), xf, parts, -1, tr.removed_channels)
	commit()
	return tr


func _key_transform_in(s: CineSection, lt: float, xf: Transform3D, parts: Array, interp: int,
		removed := PackedStringArray()) -> void:
	var vals := {}
	if parts.has("loc"):
		vals[&"loc.x"] = xf.origin.x
		vals[&"loc.y"] = xf.origin.y
		vals[&"loc.z"] = xf.origin.z
	if parts.has("rot"):
		var e := CineTransformTrack.euler_deg(xf)
		var names := [&"rot.x", &"rot.y", &"rot.z"]
		for k in 3:
			var c: CineChannel = s.channels.get(names[k])
			var v: float = e[k]
			if c != null and c.key_count() > 0:
				var near := c.sample(lt)
				v += 360.0 * round((near - v) / 360.0)
			vals[names[k]] = v
	if parts.has("scale"):
		var sc := xf.basis.get_scale()
		vals[&"scale.x"] = sc.x
		vals[&"scale.y"] = sc.y
		vals[&"scale.z"] = sc.z
	for n in vals:
		if removed.has(String(n)):
			continue   # removed by the user: not keyed
		var c: CineChannel = s.channels.get(n)
		if c == null:
			c = CineChannel.make(CineChannel.ValueType.FLOAT, 1.0 if String(n).begins_with("scale") else 0.0)
			s.channels[n] = c
		touch(c)
		var mode := interp
		var existing := KeyOps.find_key(c, lt)
		if mode < 0:
			mode = c.interps[existing] if existing >= 0 else CineChannel.Interp.CUBIC
		c.add_key(lt, vals[n], mode, c.eases[existing] if existing >= 0 else "")


## Adds an item key (events, poses) at sequence time t.
func add_item(tr: CineTrack, t: float, item: Dictionary) -> Dictionary:
	if frozen(tr):
		return {}
	begin("Add key")
	touch(tr)
	var s := section_for_key(tr, t)
	touch(s)
	var it := item.duplicate(true)
	it["t"] = s.local_time(t)
	s.add_item(it)
	commit()
	return it


## The channels a selected key stands for.
static func key_channels(k: Dictionary) -> Array:
	var s: CineSection = k.section
	if k.channel != &"":
		var c: CineChannel = s.channels.get(k.channel)
		return [c] if c != null else []
	var out: Array = []
	for n in s.channels:
		var c: CineChannel = s.channels[n]
		if KeyOps.find_key(c, float(k.t)) >= 0:
			out.append(c)
	return out


## Sets the values of the keys at local time lt of a section's channels (live; Motion Trail drag).
## values: {channel name: value}; a channel without a key there gets one, a missing channel is left
## alone.
func set_key_values_live(s: CineSection, lt: float, values: Dictionary) -> void:
	if frozen(track_of_section(s)):
		return
	touch(s)
	for n in values:
		var c: CineChannel = s.channels.get(n)
		if c != null:
			touch(c)
	revert()
	for n in values:
		var c: CineChannel = s.channels.get(n)
		if c == null:
			continue
		var i := KeyOps.find_key(c, lt)
		if i >= 0:
			c.values[i] = float(values[n])
		else:
			c.add_key(lt, values[n], CineChannel.Interp.CUBIC)
	live()


## Moves keys by dt seconds of sequence time (live). keep_original: copy instead (Alt + drag).
## Keys of one channel move together, so a key may pass over another selected key.
## Returns the moved keys (selection entries at their new times).
func move_keys_live(keys: Array, dt: float, keep_original := false) -> Array:
	var chan_times := {}    # CineChannel -> [local times]
	var chan_rate := {}     # CineChannel -> section rate
	var item_times := {}    # CineSection -> [local times]
	var all := keys
	keys = _free_keys(keys)
	# Back to the state at drag start first: the channels holding a key are found at its old time.
	revert()
	for k in keys:
		var s: CineSection = k.section
		touch(s)
		if k.item:
			if not item_times.has(s):
				item_times[s] = []
			item_times[s].append(float(k.t))
			continue
		for c in key_channels(k):
			touch(c)
			if not chan_times.has(c):
				chan_times[c] = []
				chan_rate[c] = s.rate
			if not KeyOps.has_time(chan_times[c], float(k.t)):
				chan_times[c].append(float(k.t))
	for c in chan_times:
		var dl: float = dt * chan_rate[c]
		if keep_original:
			var recs: Array = []
			for t in chan_times[c]:
				var i := KeyOps.find_key(c, t)
				if i >= 0:
					recs.append(KeyOps.key_record(c, i))
			for r in recs:
				r.t = float(r.t) + dl
				KeyOps.insert_record(c, r)
		else:
			KeyOps.move_keys(c, chan_times[c], dl)
	for s in item_times:
		var dl: float = dt * s.rate
		if keep_original:
			var copies: Array = []
			for t in item_times[s]:
				var i := KeyOps.find_item(s, t)
				if i >= 0:
					copies.append(s.items[i].duplicate(true))
			for it in copies:
				it["t"] = float(it.get("t", 0.0)) + dl
				s.add_item(it)
		else:
			KeyOps.move_items(s, item_times[s], dl)
	var out: Array = []
	for k in all:
		var nk: Dictionary = k.duplicate()
		if keys.has(k):
			nk.t = float(k.t) + dt * (k.section as CineSection).rate
		out.append(nk)
	live()
	return out


## Moves the keys so the earliest of them is at sequence time t (the others keep their distance),
## one undo step. Returns the keys at their new times (locked tracks' keys unchanged).
func set_keys_time(keys: Array, t: float) -> Array:
	var first := INF
	for k in _free_keys(keys):
		first = minf(first, KeyOps.to_seq(k.section, float(k.t)))
	if is_inf(first):
		return keys
	begin("Set key time")
	var out := move_keys_live(keys, t - first)
	commit()
	return out


## Puts every key on the frame nearest to it (sequence time at fps), one undo step. Keys that land
## on the same frame of a channel merge (the last one moved wins). Returns the keys at their new
## times.
func snap_keys_to_frames(keys: Array, fps: int) -> Array:
	begin("Snap keys to frames")
	var out: Array = []
	var free := _free_keys(keys)
	for k in keys:
		var nk: Dictionary = k.duplicate()
		out.append(nk)
		if not free.has(k):
			continue
		var s: CineSection = k.section
		var st := KeyOps.to_seq(s, float(k.t))
		var target := roundf(st * fps) / float(fps)
		var nl := KeyOps.to_local(s, target)
		var dl := nl - float(k.t)
		if absf(dl) < 1e-7:
			continue
		touch(s)
		if k.item:
			KeyOps.move_items(s, [float(k.t)], dl)
		else:
			for c in key_channels(k):
				touch(c)
				KeyOps.move_keys(c, [float(k.t)], dl)
		nk.t = nl
	commit()
	return out


func delete_keys(keys: Array, action_name := "Delete keys") -> void:
	begin(action_name)
	for k in _free_keys(keys):
		var s: CineSection = k.section
		touch(s)
		if k.item:
			KeyOps.remove_items(s, [k.t])
		else:
			for c in key_channels(k):
				touch(c)
				KeyOps.remove_keys(c, [k.t])
	commit()


## Interpolation of the selected keys (from that key to the next). ease_name for Interp.EASE,
## tangent (CineChannel.TangentMode) for Interp.CUBIC.
func set_interp(keys: Array, interp: int, ease_name := "",
		tangent: int = CineChannel.TangentMode.AUTO) -> void:
	begin("Set interpolation")
	for k in _free_keys(keys):
		if k.item:
			continue
		for c in key_channels(k):
			touch(c)
			KeyOps.set_interp(c, [k.t], interp, ease_name, tangent)
	commit()


# --- curve view (DESIGN_EDITOR 10) -----------------------------------------------------------------

## The float channel and key index of a channel key (k.channel set), or {} when it has none.
static func curve_key(k: Dictionary) -> Dictionary:
	if k.item or k.channel == &"":
		return {}
	var c: CineChannel = (k.section as CineSection).channels.get(k.channel)
	if c == null or c.is_discrete():
		return {}
	var i := KeyOps.find_key(c, float(k.t))
	return {"c": c, "i": i} if i >= 0 else {}


## Moves channel keys (k.channel set) by dt seconds of sequence time and by a value step (live):
## dv maps a CineChannel to its step (the curve view's normalized display steps each channel by
## its own scale). Returns the keys at their new times (frozen tracks' keys unchanged).
func move_curve_keys_live(keys: Array, dt: float, dv: Dictionary) -> Array:
	revert()
	var free := _free_keys(keys)
	var per := {}   # CineChannel -> [section, [local times]]
	for k in free:
		var c: CineChannel = (k.section as CineSection).channels.get(k.channel) if not k.item and k.channel != &"" else null
		if c == null or c.is_discrete():
			continue
		touch(k.section)
		touch(c)
		if not per.has(c):
			per[c] = [k.section, []]
		per[c][1].append(float(k.t))
	for c in per:
		var sec: CineSection = per[c][0]
		var dl := dt * sec.rate
		var moved := KeyOps.move_keys(c, per[c][1], dl)
		var step: float = dv.get(c, 0.0)
		if step != 0.0:
			for t in moved:
				var i := KeyOps.find_key(c, float(t))
				if i >= 0:
					c.values[i] += step
	var out: Array = []
	for k in keys:
		var nk: Dictionary = k.duplicate()
		if free.has(k) and not k.item and k.channel != &"":
			nk.t = float(k.t) + dt * (k.section as CineSection).rate
		out.append(nk)
	live()
	return out


## Sets one side of a key's tangent (side -1: in, 1: out) to a slope in value per second (live).
## A key on auto becomes user (both sides follow), a broken key or `split` changes that side only
## (the key becomes broken). weight >= 0 sets that side's weight (seconds, weighted tangents).
func set_tangent_live(k: Dictionary, side: int, slope: float, weight := -1.0, split := false) -> void:
	revert()
	if frozen(k.track):
		return
	var ck := curve_key(k)
	if ck.is_empty():
		return
	var c: CineChannel = ck.c
	var i: int = ck.i
	touch(c)
	var broken := split or c.tangent_modes[i] == CineChannel.TangentMode.BREAK
	if broken:
		c.set_tangent_mode(i, CineChannel.TangentMode.BREAK)
		if side < 0:
			c.tan_in[i] = slope
		else:
			c.tan_out[i] = slope
	else:
		c.set_tangents(i, slope, slope, false)
	if weight >= 0.0:
		if side < 0:
			c.weight_in[i] = weight
		else:
			c.weight_out[i] = weight
	# A tangent only shows on a cubic segment: make the segments next to the key cubic.
	if side > 0 and i < c.key_count() - 1:
		c.interps[i] = CineChannel.Interp.CUBIC
	elif side < 0 and i > 0:
		c.interps[i - 1] = CineChannel.Interp.CUBIC
	live()


## Adds a key on a channel at sequence time t with a value (cubic auto). One undo step. Returns the
## selection key, or {} on a frozen track.
func add_curve_key(tr: CineTrack, s: CineSection, channel_name: StringName, t: float, value: float) -> Dictionary:
	if frozen(tr):
		return {}
	begin("Add key")
	touch(s)
	var c := s.channels.get(channel_name) as CineChannel
	if c == null:
		c = s.ensure_channel(channel_name)
	touch(c)
	var lt := KeyOps.to_local(s, t)
	c.add_key(lt, value, CineChannel.Interp.CUBIC)
	commit()
	return Selection.key(tr, s, lt, channel_name)


## Runs fn(channel, index) on the float channel keys of a selection, one undo step.
func _each_curve_key(keys: Array, action_name: String, fn: Callable) -> void:
	begin(action_name)
	for k in _free_keys(keys):
		for c in key_channels(k):
			if c.is_discrete():
				continue
			var i := KeyOps.find_key(c, float(k.t))
			if i < 0:
				continue
			touch(c)
			fn.call(c, i)
	commit()


## Flat user tangents, the segments around the keys cubic (UE "Flatten").
func flatten_keys(keys: Array) -> void:
	_each_curve_key(keys, "Flatten tangents", func(c: CineChannel, i: int):
		c.set_tangents(i, 0.0, 0.0, false)
		if i < c.key_count() - 1:
			c.interps[i] = CineChannel.Interp.CUBIC
		if i > 0:
			c.interps[i - 1] = CineChannel.Interp.CUBIC)


## Weighted tangents on / off: on gives each side an explicit weight (a third of its segment, so
## the curve does not change), off goes back to the default.
func set_weighted(keys: Array, on: bool) -> void:
	_each_curve_key(keys, "Weighted tangents" if on else "Unweighted tangents", func(c: CineChannel, i: int):
		var n := c.key_count()
		c.weight_in[i] = ((c.times[i] - c.times[i - 1]) / 3.0 if i > 0 else 0.0) if on else 0.0
		c.weight_out[i] = ((c.times[i + 1] - c.times[i]) / 3.0 if i < n - 1 else 0.0) if on else 0.0)


## "Convert to Bezier": ease segments from the selected keys become cubic (DESIGN_RUNTIME 3.6).
func convert_to_bezier(keys: Array) -> void:
	_each_curve_key(keys, "Convert to Bezier", func(c: CineChannel, i: int): c.ease_to_cubic(i))


## Reduces the keys of each channel between its first and last selected key to the fewest within
## `tolerance` (value units; relative: a fraction of each channel's value range). Returns the
## number of keys removed.
func reduce_keys(keys: Array, tolerance: float, relative := false) -> int:
	var spans := {}   # CineChannel -> Vector2(local a, local b)
	for k in _free_keys(keys):
		for c in key_channels(k):
			if c.is_discrete():
				continue
			var t := float(k.t)
			spans[c] = Vector2(minf(spans[c].x, t), maxf(spans[c].y, t)) if spans.has(c) else Vector2(t, t)
	begin("Reduce keys")
	var removed := 0
	for c in spans:
		touch(c)
		var tol := tolerance
		if relative:
			var lo := INF
			var hi := -INF
			for v in (c as CineChannel).values:
				lo = minf(lo, v)
				hi = maxf(hi, v)
			tol *= maxf(hi - lo, 1e-6)
		removed += (c as CineChannel).reduce_range(spans[c].x, spans[c].y, tol)
	commit()
	return removed


## {CineChannel: Vector2(first, last selected local time)} of the float channels of the keys, and
## for each channel its section and name: [{channel, section, name, track, span}].
func _key_spans(keys: Array) -> Array:
	var at := {}
	var out: Array = []
	for k in _free_keys(keys):
		var s: CineSection = k.section
		for n in s.channels:
			var c: CineChannel = s.channels[n]
			if c.is_discrete() or (k.channel != &"" and k.channel != n) or KeyOps.find_key(c, float(k.t)) < 0:
				continue
			var t := float(k.t)
			if at.has(c):
				var e: Dictionary = out[at[c]]
				e.span = Vector2(minf(e.span.x, t), maxf(e.span.y, t))
			else:
				at[c] = out.size()
				out.append({"channel": c, "section": s, "name": StringName(n), "track": k.track, "span": Vector2(t, t)})
	return out


## The turn of an angle channel (360 for degrees, TAU for radians), 0 when the channel is no angle:
## Transform rotation (and every "<prefix>rot.x / y / z" channel, the Bone track's too), a Property
## track on rotation_degrees (degrees) or rotation (radians).
static func angle_period(track: CineTrack, channel_name: StringName) -> float:
	var n := String(channel_name)
	if n.ends_with("rot.x") or n.ends_with("rot.y") or n.ends_with("rot.z"):
		return 360.0
	if track is CinePropertyTrack:
		var p := String((track as CinePropertyTrack).property).get_slice(":", 0)
		if p.ends_with("rotation_degrees"):
			return 360.0
		if p.ends_with("rotation"):
			return TAU
	return 0.0


## Curve editor "Euler Filter" (UE): the selected rotation keys move by whole turns, and a
## Transform rotation (rot.x / y / z with the same key times) also flips to the equivalent YXZ
## triple, so each key is the nearest to the one before (CineCurveFilter.euler_filter). Other
## channels are left alone. One undo step. Returns the number of keys changed.
func euler_filter_keys(keys: Array) -> int:
	var spans := _key_spans(keys)
	begin("Euler filter")
	var changed := 0
	var done := {}
	for e in spans:
		var c: CineChannel = e.channel
		if done.has(c):
			continue
		var period := angle_period(e.track, e.name)
		if period <= 0.0:
			continue
		var n := String(e.name)
		var s: CineSection = e.section
		if period == 360.0 and n.length() >= 5 and n.substr(n.length() - 5, 4) == "rot.":
			# The three axes together over the union of their selected spans.
			var prefix := n.substr(0, n.length() - 5)
			var axes: Array = []
			var a: float = e.span.x
			var b: float = e.span.y
			for ax in ["x", "y", "z"]:
				var ac: CineChannel = s.channels.get(StringName(prefix + "rot." + ax))
				axes.append(ac)
				if ac == null:
					continue
				done[ac] = true
				touch(ac)
				for o in spans:
					if o.channel == ac:
						a = minf(a, o.span.x)
						b = maxf(b, o.span.y)
			changed += CineCurveFilter.euler_filter(axes[0], axes[1], axes[2], a, b)
		else:
			done[c] = true
			touch(c)
			changed += CineCurveFilter.unwrap(c, e.span.x, e.span.y, period)
	commit()
	return changed


## Curve editor "Smooth": the values of each channel's keys between its first and last selected key
## (CineCurveFilter.smooth: Gaussian width in seconds or Butterworth cutoff in Hz). One undo step.
## Returns the number of keys changed.
func smooth_keys(keys: Array, kind: CineCurveFilter.Smooth, strength: float) -> int:
	var spans := _key_spans(keys)
	begin("Smooth keys")
	var changed := 0
	for e in spans:
		touch(e.channel)
		changed += CineCurveFilter.smooth(e.channel, e.span.x, e.span.y, kind, strength)
	commit()
	return changed


## Imported animation bake (RUNTIME 3.8, FBX / glTF and any Animation): the tracks of `anim`, whose
## paths are relative to `root` (the AnimationPlayer's root node), become keys on `binding` (bound
## to `bound`) and on child bindings of the nodes under it (made when missing, lookup path from
## `bound`), in one section from sequence time `at` over the animation's length, sampled at the
## sequence's fps. Node position / rotation / scale tracks: a Transform track (use_origin off, the
## values are the node's local ones; rotation as YXZ euler degrees, Euler filtered). Bone tracks
## ("Skeleton3D:bone"): a Bone track on the skeleton's binding. Value and Bezier tracks of numbers,
## vectors, colours, bools and ints: Property tracks (a camera's fov is one). Blend shape tracks:
## Property tracks on "blend_shapes/<name>". tolerance > 0: each curve reduced to few keys within it
## (value units, rotation in degrees, CineChannel.fit); 0: a linear key every frame. Method,
## audio and animation tracks, and nodes outside the binding, are skipped. One undo step.
## Returns {tracks: Array, bindings: Array (made), skipped: PackedStringArray (why)}.
func bake_animation(binding: CineBinding, bound: Node, root: Node, anim: Animation, at := 0.0,
		tolerance := 0.0) -> Dictionary:
	var report := {"tracks": [], "bindings": [], "skipped": PackedStringArray()}
	if binding == null or bound == null or root == null or anim == null or binding_frozen(binding):
		return report
	var fps := float(maxi(sequence.fps, 1))
	var length := maxf(anim.length, 1.0 / fps)
	var times := PackedFloat64Array()
	var count := int(ceil(length * fps - 1e-6))
	for k in count + 1:
		times.append(minf(k / fps, length))
	# Gather by target node: {node: {xf: {part: track index}, bones: {bone: {part: index}},
	# props: [[property path, index, kind]]}}.
	var by_node := {}
	var node_order: Array = []
	for i in anim.get_track_count():
		if not anim.track_is_enabled(i):
			continue
		var path := anim.track_get_path(i)
		var names := String(path.get_concatenated_names())
		var sub := String(path.get_concatenated_subnames())
		var node: Node = root if names == "" or names == "." else root.get_node_or_null(names)
		var kind := anim.track_get_type(i)
		if node == null:
			report.skipped.append("%s: no node" % path)
			continue
		if node != bound and not bound.is_ancestor_of(node):
			report.skipped.append("%s: outside the binding's node" % path)
			continue
		if not by_node.has(node):
			by_node[node] = {"xf": {}, "bones": {}, "props": []}
			node_order.append(node)
		var g: Dictionary = by_node[node]
		match kind:
			Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D:
				var part: String = {Animation.TYPE_POSITION_3D: "loc", Animation.TYPE_ROTATION_3D: "rot",
						Animation.TYPE_SCALE_3D: "scale"}[kind]
				if sub == "":
					g.xf[part] = i
				elif node is Skeleton3D:
					if not g.bones.has(sub):
						g.bones[sub] = {}
					g.bones[sub][part] = i
				else:
					report.skipped.append("%s: a sub path on a node that is not a skeleton" % path)
			Animation.TYPE_VALUE, Animation.TYPE_BEZIER:
				if sub == "":
					report.skipped.append("%s: no property" % path)
				else:
					g.props.append([sub, i, kind])
			Animation.TYPE_BLEND_SHAPE:
				g.props.append(["blend_shapes/" + sub, i, kind])
			_:
				report.skipped.append("%s: track type %d is not baked (method, audio, animation)" % [path, kind])
	if node_order.is_empty():
		return report
	begin("Bake animation '%s'" % anim.resource_name)
	touch(binding)
	var label := anim.resource_name if anim.resource_name != "" else "animation"
	for node in node_order:
		var g: Dictionary = by_node[node]
		var b := binding if node == bound else _child_binding_for(binding, bound, node, report)
		touch(b)
		if not g.xf.is_empty():
			var tr := CineTransformTrack.new()
			tr.use_origin = false
			tr.display_name = "Transform (%s)" % label
			var s := CineSection.make(at, at + length)
			_bake_xf(s, anim, g.xf, times, tolerance, "")
			tr.sections.append(s)
			b.tracks.append(tr)
			report.tracks.append(tr)
		if not g.bones.is_empty():
			var bt := CineBoneTrack.new()
			bt.display_name = "Bones (%s)" % label
			var s := CineSection.make(at, at + length)
			var bones := PackedStringArray()
			for bone in g.bones:
				bones.append(bone)
				_bake_xf(s, anim, g.bones[bone], times, tolerance, bone + "/")
			bt.bones = bones
			bt.sections.append(s)
			b.tracks.append(bt)
			report.tracks.append(bt)
		for e in g.props:
			var tr := _bake_prop(anim, e[0], e[1], e[2], times, tolerance, at, length)
			if tr == null:
				report.skipped.append("%s: the value type is not baked" % anim.track_get_path(e[1]))
				continue
			tr.display_name = "%s (%s)" % [e[0], label]
			b.tracks.append(tr)
			report.tracks.append(tr)
	sequence.ensure_ids()
	commit()
	return report


## The child binding of `parent` for a node under `bound` (lookup path from bound), made when none
## looks it up yet.
func _child_binding_for(parent: CineBinding, bound: Node, node: Node, report: Dictionary) -> CineBinding:
	var rel := String(bound.get_path_to(node))
	for c in parent.children:
		if c != null and str(c.lookup.get("path", "")) == rel:
			return c
	var b := CineBinding.make(unique_binding_id(node.name), CineBinding.Kind.POSSESS)
	b.name = node.name
	b.lookup = {"path": rel}
	parent.children.append(b)
	report.bindings.append(b)
	return b


## Location / rotation / scale channels of a node or bone (prefix "" or "<bone>/") from the
## Animation's 3D tracks ({part: track index}).
func _bake_xf(s: CineSection, anim: Animation, parts: Dictionary, times: PackedFloat64Array, tolerance: float,
		prefix: String) -> void:
	for part in ["loc", "rot", "scale"]:
		if not parts.has(part):
			continue
		var i: int = parts[part]
		var vals := [PackedFloat64Array(), PackedFloat64Array(), PackedFloat64Array()]
		for t in times:
			var v: Vector3
			match part:
				"loc":
					v = anim.position_track_interpolate(i, t)
				"scale":
					v = anim.scale_track_interpolate(i, t)
				_:
					v = Basis(anim.rotation_track_interpolate(i, t)).get_euler(EULER_ORDER_YXZ) * (180.0 / PI)
			for k in 3:
				vals[k].append(v[k])
		if part == "rot":
			# Euler filter on dense linear keys first, so the curves do not jump by a turn.
			var tmp := [CineChannel.make(), CineChannel.make(), CineChannel.make()]
			for k in 3:
				for j in times.size():
					tmp[k].add_key(times[j], vals[k][j], CineChannel.Interp.LINEAR)
			CineCurveFilter.euler_filter(tmp[0], tmp[1], tmp[2], 0.0, times[times.size() - 1])
			for k in 3:
				vals[k] = tmp[k].values
		for k in 3:
			s.channels[StringName("%s%s.%s" % [prefix, part, ["x", "y", "z"][k]])] = _baked_channel(times, vals[k], tolerance)


## A float channel from samples: reduced within tolerance, or a linear key at every sample.
static func _baked_channel(times: PackedFloat64Array, vals: PackedFloat64Array, tolerance: float) -> CineChannel:
	if tolerance > 0.0:
		return CineChannel.fit(times, vals, tolerance)
	var c := CineChannel.make()
	for j in times.size():
		c.add_key(times[j], vals[j], CineChannel.Interp.LINEAR)
	return c


## A Property track baked from a value / Bezier / blend shape track, or null for a value type the
## Property track does not hold.
func _bake_prop(anim: Animation, prop: String, i: int, kind: int, times: PackedFloat64Array, tolerance: float,
		at: float, length: float) -> CinePropertyTrack:
	var samples: Array = []
	for t in times:
		match kind:
			Animation.TYPE_BEZIER:
				samples.append(anim.bezier_track_interpolate(i, t))
			Animation.TYPE_BLEND_SHAPE:
				samples.append(anim.blend_shape_track_interpolate(i, t))
			_:
				samples.append(anim.value_track_interpolate(i, t))
	var vt := typeof(samples[0])
	if not vt in [TYPE_FLOAT, TYPE_INT, TYPE_BOOL, TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4, TYPE_QUATERNION, TYPE_COLOR]:
		return null
	var tr := CinePropertyTrack.new()
	tr.property = NodePath(prop)
	tr.value_type = vt
	var s := CineSection.make(at, at + length)
	var names := CinePropertyTrack.channel_names_for(vt)
	if vt == TYPE_BOOL or vt == TYPE_INT:
		var c := CineChannel.make(CinePropertyTrack.channel_type_for(vt))
		var last: Variant = null
		for j in times.size():
			if j == 0 or samples[j] != last:
				c.add_key(times[j], samples[j], CineChannel.Interp.CONSTANT)
				last = samples[j]
		s.channels[&"value"] = c
	else:
		for k in names.size():
			var vals := PackedFloat64Array()
			for v in samples:
				vals.append(float(v) if vt == TYPE_FLOAT else float(v[k]))
			s.channels[names[k]] = _baked_channel(times, vals, tolerance)
	tr.sections.append(s)
	return tr


## Recording bake (TOOLS 3.5): the dense samples of a Reference track on a binding become keys of
## ordinary tracks on the same binding, through CineChannel.fit (few keys within `tolerance`, value
## units; rotation in degrees). loc / rot / scale go to a Transform track (use_origin off: recorded
## values are global, right for a node under an untransformed parent); other channels to Property
## tracks (the channel name without its .x / .y / .z or .r / .g / .b / .a suffix is the property:
## "fov", "modulate:a"); string channels are copied as they are. The Reference track is turned off
## (apply false) and kept. One undo step. Returns the new tracks.
func bake_reference(ref: CineReferenceTrack, tolerance := 0.001) -> Array:
	var b := binding_of_track(ref)
	if b == null or frozen(ref):
		return []
	var groups := {}   # property base -> {suffix: [section, channel]}; "" base = transform
	var order: Array = []
	for s in ref.sections:
		if s == null:
			continue
		for n in s.channels:
			var name := String(n)
			var base := name
			var suffix := ""
			var dot := name.rfind(".")
			if dot > 0 and name.substr(dot + 1) in ["x", "y", "z", "w", "r", "g", "b", "a"]:
				base = name.substr(0, dot)
				suffix = name.substr(dot + 1)
			if base in ["loc", "rot", "scale"]:
				base = ""
				suffix = name
			if not groups.has(base):
				groups[base] = []
				order.append(base)
			groups[base].append([s, StringName(suffix), s.channels[n]])
	begin("Bake recording")
	touch(b)
	touch(ref)
	var out: Array = []
	for base in order:
		var tr: CineTrack
		if base == "":
			tr = CineTransformTrack.new()
			(tr as CineTransformTrack).use_origin = false
		else:
			var p := CinePropertyTrack.new()
			p.property = NodePath(base)
			var sfx: Array = groups[base].map(func(e): return String(e[1]))
			if sfx.has("r") or sfx.has("g") or sfx.has("b") or sfx.has("a"):
				p.value_type = TYPE_COLOR
			elif sfx.has("w"):
				p.value_type = TYPE_QUATERNION
			elif sfx.has("z"):
				p.value_type = TYPE_VECTOR3
			elif sfx.has("y"):
				p.value_type = TYPE_VECTOR2
			elif (groups[base][0][2] as CineChannel).value_type == CineChannel.ValueType.STRING:
				p.value_type = TYPE_STRING
			else:
				p.value_type = TYPE_FLOAT
			tr = p
		var secs := {}   # ref section -> new section
		for e in groups[base]:
			var rs: CineSection = e[0]
			if not secs.has(rs):
				var ns := CineSection.make(rs.start, rs.end)
				ns.clip_in = rs.clip_in
				ns.rate = rs.rate
				ns.pre = rs.pre
				ns.post = rs.post
				secs[rs] = ns
				tr.sections.append(ns)
			var src: CineChannel = e[2]
			var cname: StringName = e[1] if e[1] != &"" else &"value"
			var nc: CineChannel
			if src.is_discrete():
				nc = src.duplicate(true)
			else:
				nc = CineChannel.fit(src.times, src.values, tolerance)
			(secs[rs] as CineSection).channels[cname] = nc
		b.tracks.append(tr)
		out.append(tr)
	ref.apply = false
	sequence.ensure_ids()
	commit()
	return out


# --- folders and colour labels (stage 8, DESIGN_EDITOR 4) --------------------------------------------

## Sets the colour label of a binding or track (alpha 0 removes it), one undo step.
func set_label(obj: Resource, color: Color) -> void:
	if obj == null or obj.get("id") == null:
		return
	begin("Colour label")
	touch(sequence)
	var l: Dictionary = sequence.labels.duplicate()
	if color.a <= 0.0:
		l.erase(obj.id)
	else:
		l[obj.id] = color
	sequence.labels = l
	commit()


## The folder that holds a top level binding, a master track or a folder, null for none.
func folder_of(obj: Resource) -> CineFolder:
	return sequence.folder_of(obj)


## True when obj can go in a folder (null: out of its folder): a top level binding or one in an Empty,
## a master track, a folder (not into itself or below it).
func can_move_to_folder(obj: Resource, folder: CineFolder = null) -> bool:
	if obj is CineFolder:
		return folder == null or not obj.with_below().has(folder)
	if obj is CineTrack:
		return sequence.master_tracks.has(obj)
	return obj is CineBinding and (sequence.bindings.has(obj) or empty_of(obj) != null)


## Moves top level bindings, master tracks and folders into a folder (null: to the top level), one
## undo step. at: an object of the same kind in that place, whose position the moved one takes.
func move_to_folder(objs: Array, folder: CineFolder, at: Resource = null) -> void:
	objs = objs.filter(func(o): return can_move_to_folder(o, folder))
	if objs.is_empty():
		return
	begin("Move to folder" if folder != null else "Move out of folder")
	touch(sequence)
	for obj in objs:
		if at != null and not (at is CineBinding and obj is CineBinding or at is CineTrack and obj is CineTrack
				or at is CineFolder and obj is CineFolder):
			at = null   # another kind has its own list: no place to take (typed arrays refuse it)
		_leave_empty(obj)
		var same := folder_of(obj) == folder
		var list: Array = _order_list(obj)
		var to := list.find(at)   # in the same place: takes its index, as move_binding()
		if not same:
			_leave_folder(obj)
			_join_folder(obj, folder)
			list = _order_list(obj)
		if at == null or at == obj or not list.has(at):
			continue
		list.erase(obj)
		list.insert(to if same else list.find(at), obj)
	commit()


## The array that gives obj its order among its siblings.
func _order_list(obj: Resource) -> Array:
	if obj is CineFolder:
		var f := folder_of(obj)
		return f.folders if f != null else sequence.folders
	return sequence.bindings if obj is CineBinding else sequence.master_tracks


## Takes a binding out of the Empty it is in, to the top level. Inside an open transaction.
func _leave_empty(obj: Resource) -> void:
	var e := empty_of(obj)
	if e != null:
		touch(e)
		touch(sequence)
		e.children.erase(obj)
		sequence.bindings.append(obj)


## Takes obj out of its folder (a folder: out of the tree), inside an open transaction.
func _leave_folder(obj: Resource) -> void:
	var f := folder_of(obj)
	if f != null:
		touch(f)
		f.items.erase(obj)
		f.folders.erase(obj)
	elif obj is CineFolder:
		touch(sequence)
		sequence.folders.erase(obj)


## Puts obj (in no folder) in a folder, null: the top level. Inside an open transaction.
func _join_folder(obj: Resource, folder: CineFolder) -> void:
	if folder != null:
		touch(folder)
		(folder.folders if obj is CineFolder else folder.items).append(obj)
	elif obj is CineFolder:
		touch(sequence)
		sequence.folders.append(obj)


## A new folder in parent (null: at the top level) holding objs, one undo step.
func add_folder(folder_name: String, parent: CineFolder = null, objs: Array = []) -> CineFolder:
	var f := CineFolder.make(folder_name)
	begin("New folder")
	touch(sequence)
	_join_folder(f, parent)
	for obj in objs:
		if can_move_to_folder(obj, f):
			_leave_empty(obj)
			_leave_folder(obj)
			_join_folder(obj, f)
	commit()
	return f


## A folder name not in use: base, base 2, base 3...
func unique_folder_name(base := "Folder") -> String:
	var names: Array = sequence.all_folders().map(func(f): return f.name)
	var n := base
	var i := 2
	while names.has(n):
		n = "%s %d" % [base, i]
		i += 1
	return n


## Removes a folder; what is in it goes to the folder above it (or the top level).
func remove_folder(folder: CineFolder) -> void:
	begin("Remove folder")
	touch(sequence)
	var parent := folder_of(folder)
	var list := _order_list(folder)
	var i := list.find(folder)
	if parent != null:
		touch(parent)
		parent.items.append_array(folder.items)
	list.remove_at(i)
	for c in folder.folders:
		list.insert(i, c)
		i += 1
	sequence.pins.erase(folder)
	commit()


## Index delta that moves a binding, track or folder one place up (dir -1) / down (1) among the ones
## in the same folder, 0 when it is the first / last of them.
func sibling_step(obj: Resource, dir: int) -> int:
	var list: Array = []
	if obj is CineBinding:
		list = _binding_list_of(obj).get("array", [])
	elif obj is CineFolder:
		list = _order_list(obj)
	else:
		var owner := owner_of_track(obj)
		list = owner.tracks if owner is CineBinding else sequence.master_tracks
	var i := list.find(obj)
	var j := i + dir
	while i >= 0 and j >= 0 and j < list.size():
		if list[j] != null and folder_of(list[j]) == folder_of(obj) \
				and not (list[j] is CineTrack and Rows.is_single(list[j])):
			return j - i
		j += dir
	return 0


## Moves a folder up / down among its siblings.
func move_folder(folder: CineFolder, delta: int) -> void:
	var list := _order_list(folder)
	var j := list.find(folder) + delta
	if delta != 0 and j >= 0 and j < list.size():
		move_to_folder([folder], folder_of(folder), list[j])


# --- time editing (stage 8, DESIGN_EDITOR 5.1) -----------------------------------------------------

## Every track of the sequence: master tracks, then the bindings' (children included).
func all_tracks() -> Array:
	var out: Array = []
	for t in sequence.master_tracks:
		if t != null:
			out.append(t)
	for b in sequence.all_bindings():
		for t in b.tracks:
			if t != null:
				out.append(t)
	return out


## Splits a section at sequence time t (Ctrl + /): s ends at t, a copy starts there (clip_in carries
## the content on, so nothing moves). Each channel gets a key at the cut on both sides (the value and
## slope there; the keys next to the cut keep their slopes) and loses the keys of the other side;
## items go to the side they are on (one at the cut goes right). The left part keeps ease in, the
## right part ease out; a camera cut's right part has no blend in, its left part no blend out.
## Returns the right part, null when t is not inside or the track is locked.
func split_section(s: CineSection, t: float) -> CineSection:
	var tr := track_of_section(s)
	if tr == null or frozen(tr) or t <= s.start + 1e-4 or t >= s.end - 1e-4:
		return null
	begin("Split section")
	touch(tr)
	touch(s)
	var lt := s.local_time(t)
	var right: CineSection = s.duplicate()
	right.channels = {}
	right.items = s.items.duplicate(true)
	right.params = s.params.duplicate(true)
	for n in s.channels:
		var c: CineChannel = s.channels[n]
		if c == null:
			continue
		touch(c)
		var rc := _copy_channel(c)
		right.channels[n] = rc
		_cut_channel(c, lt, true)
		_cut_channel(rc, lt, false)
	var left_items: Array[Dictionary] = []
	for it in s.items:
		if float(it.get("t", 0.0)) < lt - 1e-6:
			left_items.append(it)
	s.items = left_items
	var right_items: Array[Dictionary] = []
	for it in right.items:
		if float(it.get("t", 0.0)) >= lt - 1e-6:
			right_items.append(it)
	right.items = right_items
	right.start = t
	right.clip_in = lt
	s.end = t
	right.ease_in = 0.0
	s.ease_out = 0.0
	s.ease_in = minf(s.ease_in, s.length())
	right.ease_out = minf(right.ease_out, right.length())
	if tr is CineCameraCutTrack:
		for k in ["blend_in", "from_game", "arc", "lock_prev", "blend_curve"]:
			right.params.erase(k)
		for k in ["blend_out", "blend_out_curve"]:
			s.params.erase(k)
	tr.sections.insert(tr.sections.find(s) + 1, right)
	commit()
	return right


## A copy of a channel with its own key arrays (Resource.duplicate() shares packed arrays).
static func _copy_channel(c: CineChannel) -> CineChannel:
	var n := CineChannel.new()
	for p in ["value_type", "default_value"]:
		n.set(p, c.get(p))
	for p in ["times", "values", "strings", "interps", "eases", "tangent_modes", "tan_in", "tan_out",
			"weight_in", "weight_out"]:
		n.set(p, c.get(p).duplicate())
	return n


## Keeps one side of a channel at local time lt (left: the keys before, else after) with a key at lt
## holding the value and slope there. The kept neighbour of the cut keeps its slopes.
static func _cut_channel(c: CineChannel, lt: float, left: bool) -> void:
	if c.key_count() == 0:
		return
	var at := KeyOps.find_key(c, lt)
	if at < 0:
		var seg := c.segment_index(lt)
		var interp := c.interps[clampi(seg, 0, c.key_count() - 1)]
		var h := 1e-4
		var slope := 0.0
		if not c.is_discrete():
			slope = (c.sample(lt + h) - c.sample(lt - h)) / (2.0 * h)
		# Freeze the automatic slopes next to the cut: they depend on keys about to go.
		for i in c.key_count():
			if c.interps[i] == CineChannel.Interp.CUBIC or (i > 0 and c.interps[i - 1] == CineChannel.Interp.CUBIC):
				if c.tangent_modes[i] == CineChannel.TangentMode.AUTO:
					c.set_tangent_mode(i, CineChannel.TangentMode.BREAK)
		var rec := {"t": lt, "v": 0.0 if c.is_discrete() else c.sample(lt), "s": "",
			"interp": interp, "ease": c.eases[clampi(seg, 0, c.key_count() - 1)],
			"tmode": CineChannel.TangentMode.USER, "tin": slope, "tout": slope}
		if c.is_discrete():
			var v: Variant = c.sample_variant(lt)
			if v is String:
				rec.s = v
			else:
				rec.v = float(v)
		at = KeyOps.insert_record(c, rec)
	for i in range(c.key_count() - 1, -1, -1):
		if (left and c.times[i] > lt + 1e-6) or (not left and c.times[i] < lt - 1e-6):
			c.remove_key(i)


## Trims a section's start (edge < 0) or end to sequence time t, the content staying in place
## (Ctrl + , / Ctrl + .). ripple: the later sections of the track follow the end (or the start's
## cut is pulled back: the sections after it move left by what was cut).
func trim_section(s: CineSection, edge: int, t: float, ripple := false) -> bool:
	var tr := track_of_section(s)
	if tr == null or frozen(tr) or t <= s.start + 1e-4 or t >= s.end - 1e-4:
		return false
	begin("Trim section")
	var old_start := s.start
	var old_end := s.end
	resize_section_live(s, edge, t)
	if ripple:
		var dt := (t - old_end) if edge > 0 else (old_start - t)
		if edge < 0:
			# Cutting the head: the section and everything after it on the track moves left.
			s.start -= t - old_start
			s.end -= t - old_start
		_ripple_track(tr, old_end, dt, [s])
	commit()
	return true


## Moves every section of tr starting at or after `from` by dt (not the ones in skip).
func _ripple_track(tr: CineTrack, from: float, dt: float, skip: Array = []) -> void:
	for o in tr.sections:
		if o == null or skip.has(o) or o.start < from - 1e-4:
			continue
		touch(o)
		o.start += dt
		o.end += dt


## Ripple delete: removes the sections and pulls the later sections of each track left by the
## deleted length (DESIGN_EDITOR 5.1, track scope). Locked tracks are left alone.
func ripple_delete_sections(secs: Array) -> void:
	secs = _free_sections(secs)
	if secs.is_empty():
		return
	begin("Ripple delete")
	var sorted := secs.duplicate()
	sorted.sort_custom(func(a, b): return a.start > b.start)
	for s in sorted:
		var tr := track_of_section(s)
		if tr == null:
			continue
		touch(tr)
		tr.sections.erase(s)
		_ripple_track(tr, s.end, -(s.end - s.start))
	commit()


## Inserts dt seconds at sequence time t: everything at or after t moves later (sections starting
## there, the keys and items after t of a section across t, markers, ranges), the sequence grows.
func insert_time(t: float, dt: float) -> void:
	if dt <= 0.0:
		return
	begin("Insert time")
	touch(sequence)
	for tr in all_tracks():
		if frozen(tr):
			continue
		for s in tr.sections:
			if s == null:
				continue
			if s.start >= t - 1e-4:
				touch(s)
				s.start += dt
				s.end += dt
			elif s.end > t + 1e-4:
				touch(s)
				_shift_content(s, t, INF, dt)
				s.end += dt
	for m in sequence.markers:
		if m != null and m.time >= t - 1e-4:
			touch(m)
			m.time += dt
	sequence.length += dt
	sequence.play_range = _map_range(sequence.play_range, func(x): return x + dt if x >= t - 1e-4 else x)
	sequence.selection_range = _map_range(sequence.selection_range, func(x): return x + dt if x >= t - 1e-4 else x)
	commit()


## Deletes the time between a and b (the selection range): what is in it goes (sections inside it,
## keys, items and markers in it), what is after it moves left, sections across it get shorter, the
## sequence too.
func delete_time(a: float, b: float) -> void:
	if b <= a + 1e-6:
		return
	var d := b - a
	var map := func(x: float) -> float: return x if x < a else (a if x < b else x - d)
	begin("Delete time")
	touch(sequence)
	for tr in all_tracks():
		if frozen(tr):
			continue
		touch(tr)
		var keep: Array[CineSection] = []
		for s in tr.sections:
			if s == null:
				continue
			if s.start >= a - 1e-4 and s.end <= b + 1e-4:
				continue    # inside: gone
			keep.append(s)
			if s.end <= a + 1e-4:
				continue
			touch(s)
			if s.start >= b - 1e-4:
				s.start -= d
				s.end -= d
				continue
			# Across the range: its keys in it go, the ones after it come back by d.
			_remove_content(s, a, b)
			if s.start < a:
				_shift_content(s, b, INF, -d)
			else:
				s.clip_in += (b - s.start) * s.rate
				s.start = a
			s.end = map.call(s.end)
			s.ease_in = minf(s.ease_in, s.length())
			s.ease_out = minf(s.ease_out, s.length())
		tr.sections = keep
	var ms: Array[CineMarker] = []
	for m in sequence.markers:
		if m == null:
			continue
		if m.time >= a - 1e-4 and m.time < b - 1e-4:
			continue
		if m.time >= b - 1e-4:
			touch(m)
			m.time -= d
		ms.append(m)
	sequence.markers = ms
	sequence.length = maxf(sequence.length - d, 1.0 / float(maxi(sequence.fps, 1)))
	sequence.play_range = _map_range(sequence.play_range, map)
	sequence.selection_range = Vector2(-1, -1)
	commit()


static func _map_range(r: Vector2, map: Callable) -> Vector2:
	return Vector2(map.call(r.x) if r.x >= 0.0 else r.x, map.call(r.y) if r.y >= 0.0 else r.y)


## Moves a section's keys and items whose sequence time is in [from, to) by dt seconds.
func _shift_content(s: CineSection, from: float, to: float, dt: float) -> void:
	var dl := dt * s.rate
	for c in s.channels.values():
		if c == null:
			continue
		var at: Array = []
		for i in c.key_count():
			var x := KeyOps.to_seq(s, c.times[i])
			if x >= from - 1e-6 and x < to:
				at.append(c.times[i])
		if not at.is_empty():
			touch(c)
			KeyOps.move_keys(c, at, dl)
	var its: Array = []
	for it in s.items:
		var x := KeyOps.to_seq(s, float(it.get("t", 0.0)))
		if x >= from - 1e-6 and x < to:
			its.append(float(it.get("t", 0.0)))
	if not its.is_empty():
		KeyOps.move_items(s, its, dl)


## Removes a section's keys and items whose sequence time is in [a, b).
func _remove_content(s: CineSection, a: float, b: float) -> void:
	for c in s.channels.values():
		if c == null:
			continue
		var at: Array = []
		for i in c.key_count():
			var x := KeyOps.to_seq(s, c.times[i])
			if x >= a - 1e-6 and x < b - 1e-6:
				at.append(c.times[i])
		if not at.is_empty():
			touch(c)
			KeyOps.remove_keys(c, at)
	var its: Array = []
	for it in s.items:
		var x := KeyOps.to_seq(s, float(it.get("t", 0.0)))
		if x >= a - 1e-6 and x < b - 1e-6:
			its.append(float(it.get("t", 0.0)))
	if not its.is_empty():
		KeyOps.remove_items(s, its)


## Scales the times of the selected keys around pivot (sequence time) by factor, one undo step.
## Returns the keys at their new times.
func scale_keys(keys: Array, pivot: float, factor: float) -> Array:
	if factor <= 0.0:
		return keys
	var free := _free_keys(keys)
	begin("Scale key times")
	var out := retime_live({"keys": free, "sections": []}, pivot, factor, 0.0, keys)
	commit()
	return out


## Aligns sections: each moves (with its content) so its start (edge < 0) or end is at t.
func align_sections(secs: Array, t: float, edge: int) -> void:
	secs = _free_sections(secs)
	if secs.is_empty():
		return
	begin("Align sections")
	for s in secs:
		touch(s)
		var dt: float = t - (s.start if edge < 0 else s.end)
		s.start += dt
		s.end += dt
	commit()


# --- subsequences and takes (stage 7, DESIGN_RUNTIME 5, EDITOR 11) --------------------------------------

## Sets the child sequence of a Sub / Shot section (one undo step). Refused (false) when it would make
## the sequence play itself.
func set_sub_sequence(s: CineSection, child: CineSequence) -> bool:
	if CineSubTrack.would_cycle(sequence, child):
		return false
	begin("Set subsequence")
	touch(s)
	if (s.params.get("takes", []) as Array).is_empty():
		s.params["sequence"] = child
	else:
		var takes: Array = (s.params.takes as Array).duplicate()
		takes[clampi(int(s.params.get("take_index", 0)), 0, takes.size() - 1)] = child
		s.params["takes"] = takes
	commit()
	return true


## "Fit to the Child": the section's end where its child's clock ends (the child's Time tracks
## make it longer or shorter than the child's length), from its start, clip_in and rate. One undo
## step; false (nothing done) without a child, for a rate of 0 or less, a locked track, or when
## the end is already there.
func fit_sub_to_child(s: CineSection) -> bool:
	var tr := track_of_section(s)
	var child := CineSubTrack.sequence_of(s)
	if tr == null or frozen(tr) or child == null or s.rate <= 1e-9:
		return false
	var end_t := s.start + (child.time_warp().clock_length() - s.clip_in) / s.rate
	end_t = maxf(end_t, s.start + 1.0 / float(maxi(sequence.fps, 1)))
	if absf(end_t - s.end) < 1e-6:
		return false
	begin("Fit to the child")
	touch(s)
	s.end = end_t
	s.ease_in = minf(s.ease_in, s.length())
	s.ease_out = minf(s.ease_out, s.length())
	commit()
	return true


## The file a new take of `path` goes to: <name>_t02.tres, _t03... (the first free one; a name that
## already ends in _tNN counts on from it).
static func take_path(path: String, exists: Callable = func(p): return FileAccess.file_exists(p)) -> String:
	var dir := path.get_base_dir()
	var base := path.get_file().get_basename()
	var ext := path.get_extension() if path.get_extension() != "" else "tres"
	var rx := RegEx.create_from_string("_t(\\d+)$")
	var m := rx.search(base)
	var n := 2
	if m != null:
		n = int(m.get_string(1)) + 1
		base = base.substr(0, m.get_start())
	while true:
		var p := "%s/%s_t%02d.%s" % [dir, base, n, ext]
		if not exists.call(p):
			return p
		n += 1
	return ""


## Shot "New Take": copies the current take (the section's sequence) to a new file next to it, adds
## it to the section's takes and switches to it (one undo step; the file stays on undo). Returns the
## new take, null when the current one has no file or the copy cannot be saved.
func new_take(s: CineSection) -> CineSequence:
	var cur := CineSubTrack.sequence_of(s)
	if cur == null or cur.resource_path == "" or cur.resource_path.contains("::"):
		return null
	var path := take_path(cur.resource_path)
	var copy: CineSequence = cur.duplicate(true)
	copy.authored = true
	if ResourceSaver.save(copy, path) != OK:
		return null
	copy.take_over_path(path)
	begin("New take")
	touch(s)
	var takes: Array = (s.params.get("takes", []) as Array).duplicate()
	if takes.is_empty():
		takes.append(cur)
	takes.append(copy)
	s.params["takes"] = takes
	s.params["take_index"] = takes.size() - 1
	s.params.erase("sequence")
	commit()
	return copy


func switch_take(s: CineSection, i: int) -> void:
	var takes: Array = s.params.get("takes", [])
	if i < 0 or i >= takes.size():
		return
	begin("Switch take")
	touch(s)
	s.params["take_index"] = i
	commit()


## Removes a take from the list (its file stays). The last take cannot be removed.
func delete_take(s: CineSection, i: int) -> void:
	var takes: Array = (s.params.get("takes", []) as Array).duplicate()
	if takes.size() < 2 or i < 0 or i >= takes.size():
		return
	begin("Delete take")
	touch(s)
	takes.remove_at(i)
	var cur := int(s.params.get("take_index", 0))
	if cur > i or cur >= takes.size():
		cur = maxi(cur - 1, 0)
	s.params["takes"] = takes
	s.params["take_index"] = cur
	commit()


## Deletes keys, sections and markers of a selection in one action.
func delete_selection(sel) -> void:
	begin("Delete")
	for k in _free_keys(sel.keys):
		var s: CineSection = k.section
		touch(s)
		if k.item:
			KeyOps.remove_items(s, [k.t])
		else:
			for c in key_channels(k):
				touch(c)
				KeyOps.remove_keys(c, [k.t])
	for s in _free_sections(sel.sections):
		var tr := track_of_section(s)
		if tr != null:
			touch(tr)
			tr.sections.erase(s)
	if not sel.markers.is_empty():
		touch(sequence)
		for m in sel.markers:
			sequence.markers.erase(m)
	commit()


# --- clipboard -------------------------------------------------------------------------------------

## Copies keys: entries keep their track, channel and time offset from the first copied key.
static func copy_keys(keys: Array) -> Array:
	if keys.is_empty():
		return []
	var t0 := INF
	for k in keys:
		t0 = minf(t0, KeyOps.to_seq(k.section, float(k.t)))
	var out: Array = []
	for k in keys:
		var s: CineSection = k.section
		var e := {"track": k.track, "channel": k.channel, "item": k.item,
				"dt": KeyOps.to_seq(s, float(k.t)) - t0, "data": {}}
		if k.item:
			var i := KeyOps.find_item(s, float(k.t))
			if i >= 0:
				e.data = s.items[i].duplicate(true)
		else:
			for n in s.channels:
				var c: CineChannel = s.channels[n]
				if k.channel != &"" and n != k.channel:
					continue
				var i := KeyOps.find_key(c, float(k.t))
				if i >= 0:
					e.data[n] = KeyOps.key_record(c, i)
		out.append(e)
	return out


## Pastes copied keys at sequence time t. Keys go back to their own track when it is still in the
## sequence, else to `fallback` when it has the same type. Returns the pasted keys.
func paste_keys(clip: Array, t: float, fallback: CineTrack = null) -> Array:
	var pasted: Array = []
	begin("Paste keys")
	for e in clip:
		var tr: CineTrack = e.track
		if owner_of_track(tr) == null:
			tr = fallback
			if tr == null or e.track.type_name() != tr.type_name():
				continue
		if frozen(tr):
			continue
		touch(tr)
		var at: float = t + float(e.dt)
		var s := section_for_key(tr, at)
		touch(s)
		var lt := s.local_time(at)
		if e.item:
			var it: Dictionary = e.data.duplicate(true)
			it["t"] = lt
			s.add_item(it)
		else:
			for n in e.data:
				var c: CineChannel = s.channels.get(n)
				if c == null:
					var src: Dictionary = e.data[n]
					c = CineChannel.make(CineChannel.ValueType.FLOAT, 0.0)
					if src.has("s") and src.s != "":
						c.value_type = CineChannel.ValueType.STRING
					s.channels[n] = c
				touch(c)
				var rec: Dictionary = e.data[n].duplicate()
				rec.t = lt
				KeyOps.insert_record(c, rec)
		pasted.append(Selection.key(tr, s, lt, e.channel, e.item))
	commit()
	return pasted


# --- markers ----------------------------------------------------------------------------------------

func add_marker(t: float, kind := CineMarker.Kind.LABEL, marker_name := &"") -> CineMarker:
	var m := CineMarker.make(marker_name if marker_name != &"" else unique_marker_name(), t, kind)
	begin("Add marker")
	touch(sequence)
	sequence.add_marker(m)
	if not sequence.marker_group_visible(&""):
		_set_group(&"", true)   # a new marker is seen
	commit()
	return m


func remove_marker(m: CineMarker) -> void:
	begin("Delete marker")
	touch(sequence)
	sequence.markers.erase(m)
	commit()


## Entry of a marker group in sequence.marker_groups, added when missing. Inside an open transaction.
func _set_group(group: StringName, on: bool) -> void:
	for g in sequence.marker_groups:
		if StringName(str(g.get("name", ""))) == group:
			g["visible"] = on
			return
	sequence.marker_groups.append({"name": String(group), "visible": on})


## A new marker group holding ms, one undo step. Returns its name (made unique).
func add_marker_group(base := "Group", ms: Array = []) -> StringName:
	var used := sequence.marker_group_names()
	var n := 1
	while used.has(StringName("%s %d" % [base, n])):
		n += 1
	var group := StringName("%s %d" % [base, n])
	begin("New marker group")
	touch(sequence)
	_set_group(group, true)
	for m in ms:
		touch(m)
		m.group = group
	commit()
	return group


## Moves markers to a group (&"": the default one).
func set_marker_group(ms: Array, group: StringName) -> void:
	begin("Marker group")
	for m in ms:
		touch(m)
		m.group = group
	commit()


## Shows / hides the markers of a group in the editor (its gates still work).
func set_marker_group_visible(group: StringName, on: bool) -> void:
	begin("Show markers" if on else "Hide markers")
	touch(sequence)
	_set_group(group, on)
	commit()


## Renames a group (not the default one). False when the name is empty or in use.
func rename_marker_group(group: StringName, new_name: String) -> bool:
	var to := StringName(new_name.strip_edges())
	if group == &"" or to == &"" or sequence.marker_group_names().has(to):
		return false
	begin("Rename marker group")
	touch(sequence)
	_set_group(group, sequence.marker_group_visible(group))
	for g in sequence.marker_groups:
		if StringName(str(g.get("name", ""))) == group:
			g["name"] = String(to)
	for m in sequence.markers:
		if m.group == group:
			touch(m)
			m.group = to
	commit()
	return true


## Removes a group; its markers go to the default one.
func remove_marker_group(group: StringName) -> void:
	if group == &"":
		return
	begin("Remove marker group")
	touch(sequence)
	sequence.marker_groups = sequence.marker_groups.filter(func(g): return StringName(str(g.get("name", ""))) != group)
	for m in sequence.markers:
		if m.group == group:
			touch(m)
			m.group = &""
	commit()


## Moves the selection by dt seconds in one action (Ctrl + Left / Right): the selected keys, or
## without keys the selected sections (their keys go with them), or without both the markers.
## Returns the keys at their new times.
func nudge(sel, dt: float) -> Array:
	var keys: Array = sel.keys
	begin("Nudge")
	if not sel.keys.is_empty():
		keys = move_keys_live(sel.keys, dt)
	elif not sel.sections.is_empty():
		move_sections_live(sel.sections, dt)
	elif not sel.markers.is_empty():
		move_markers_live(sel.markers, dt)
	commit()
	return keys


func move_markers_live(ms: Array, dt: float) -> void:
	for m in ms:
		touch(m)
	touch(sequence)
	revert()
	for m in ms:
		m.time = clampf(m.time + dt, 0.0, sequence.length)
	sequence.markers.sort_custom(func(a, b): return a.time < b.time)
	live()


# --- layer bars (UX review E3) --------------------------------------------------------------------

## True for a section that is a band: it covers the whole sequence on a plain track (not a clip of
## a laned track, not a camera cut). A layer bar moves its keys, not the section.
func is_band_section(tr: CineTrack, s: CineSection) -> bool:
	return not Rows.is_laned(tr) and not Rows.is_single(tr) \
			and s.start <= 1e-4 and s.end >= sequence.length - 1e-4


## What the layer bar of a binding moves: {keys: selection entries of the keys of band sections
## (one per key time of a section, items apart), sections: the bounded sections, start / end: the
## time span of both (start > end when there is nothing)}. Every track under the binding and its
## children, locked and disabled ones left out (tracks: the ones in it).
func layer_of(b: CineBinding) -> Dictionary:
	var out := {"keys": [], "sections": [], "start": INF, "end": -INF, "tracks": []}
	var tracks: Array = []
	_tracks_below(b, tracks)
	for tr in tracks:
		if frozen(tr):
			continue
		out.tracks.append(tr)
		for s in tr.sections:
			if s == null:
				continue
			if not is_band_section(tr, s):
				out.sections.append(s)
				out.start = minf(out.start, s.start)
				out.end = maxf(out.end, s.end)
				continue
			var marks: Array = []
			for lt in KeyOps.union_times(s.channels.values()):
				marks.append(Selection.key(tr, s, lt, &"", false))
			for it in s.items:
				marks.append(Selection.key(tr, s, float(it.get("t", 0.0)), &"", true))
			for k in marks:
				var st := KeyOps.to_seq(s, float(k.t))
				if st < s.start - 1e-4 or st > s.end + 1e-4:
					continue
				out.keys.append(k)
				out.start = minf(out.start, st)
				out.end = maxf(out.end, st)
	return out


static func _tracks_below(b: CineBinding, out: Array) -> void:
	for t in b.tracks:
		if t != null:
			out.append(t)
	for c in b.children:
		if c != null:
			_tracks_below(c, out)


## Retimes a layer (layer_of()) live: every time x goes to pivot + (x - pivot) * factor + dt. Keys
## of band sections move one by one; a bounded section moves by where its start goes and keeps its
## length (its content with it). factor 1 moves, another factor scales around pivot.
## keep: selection entries to carry along. Returns them at their new times.
func retime_live(layer: Dictionary, pivot: float, factor: float, dt: float, keep: Array = []) -> Array:
	var map := func(x: float) -> float: return pivot + (x - pivot) * factor + dt
	for k in layer.keys:
		touch(k.section)
	for s in layer.sections:
		touch(s)
	# Back to the state at drag start: the channels holding a key are found at its old time.
	revert()
	var chan_moves := {}    # CineChannel -> {old local t: new local t}
	var item_moves := {}    # CineSection -> {old local t: new local t}
	var moved: Array = []   # [old entry, new local t]
	for k in layer.keys:
		var s: CineSection = k.section
		var nl := s.local_time(map.call(KeyOps.to_seq(s, float(k.t))))
		moved.append([k, nl])
		if k.item:
			if not item_moves.has(s):
				item_moves[s] = {}
			item_moves[s][float(k.t)] = nl
			continue
		for c in key_channels(k):
			touch(c)
			if not chan_moves.has(c):
				chan_moves[c] = {}
			chan_moves[c][float(k.t)] = nl
	for c in chan_moves:
		var recs: Array = []
		var idx: Array = []
		for t in chan_moves[c]:
			var i := KeyOps.find_key(c, t)
			if i >= 0 and not idx.has(i):
				idx.append(i)
				var rec := KeyOps.key_record(c, i)
				rec.t = chan_moves[c][t]
				recs.append(rec)
		idx.sort()
		for j in range(idx.size() - 1, -1, -1):
			c.remove_key(idx[j])
		for rec in recs:
			KeyOps.insert_record(c, rec)
	for s in item_moves:
		var its: Array = []
		for t in item_moves[s]:
			var i := KeyOps.find_item(s, t)
			if i >= 0:
				its.append([s.items[i], item_moves[s][t]])
		for pair in its:
			pair[0]["t"] = pair[1]
		s.items.sort_custom(func(a, b): return float(a.get("t", 0.0)) < float(b.get("t", 0.0)))
	for s in layer.sections:
		var length: float = s.end - s.start
		s.start = map.call(s.start)
		s.end = s.start + length
	live()
	var out: Array = []
	for e in keep:
		var ne: Dictionary = e.duplicate()
		for pair in moved:
			if Selection.same_key(pair[0], e):
				ne.t = pair[1]
				break
		out.append(ne)
	return out
