@tool
extends RefCounted
## What the editor inspector shows for the properties of an object: the category (class), the
## group path ("Light", "Shadow"...) and the label ("light_energy" -> "Energy"). The outliner names
## Property tracks with it and the "Add track" menu lists the properties the same way.
## Pure data code (no editor API), unit tested. Editor only, no class_name.

const SEP := " > "


## The properties the inspector lists, in its order:
## [{name: String, label: String, category: String, path: Array[String], type: int}]
## path: the groups, sub groups and "/" sections the property sits under.
static func entries(obj: Object) -> Array:
	var out: Array = []
	if obj == null:
		return out
	var category := ""
	var group := ""
	var group_base := ""
	var sub := ""
	var sub_base := ""
	for p in obj.get_property_list():
		var usage := int(p.usage)
		var n := str(p.name)
		if usage & PROPERTY_USAGE_CATEGORY:
			category = category_name(n, str(p.get("hint_string", "")))
			group = ""
			group_base = ""
			sub = ""
			sub_base = ""
			continue
		if usage & PROPERTY_USAGE_GROUP:
			group = n
			group_base = str(p.get("hint_string", ""))
			sub = ""
			sub_base = ""
			continue
		if usage & PROPERTY_USAGE_SUBGROUP:
			sub = n
			sub_base = str(p.get("hint_string", ""))
			continue
		if not (usage & PROPERTY_USAGE_EDITOR):
			continue
		# A property that does not start with the prefix of its group ends the group.
		var short := n
		if sub != "" and sub_base != "":
			if short.begins_with(sub_base):
				short = short.substr(sub_base.length())
			elif not sub_base.begins_with(short):
				sub = ""
				sub_base = ""
		if group != "" and group_base != "" and sub == "":
			if short.begins_with(group_base):
				short = short.substr(group_base.length())
			elif not group_base.begins_with(short):
				group = ""
				group_base = ""
		var path: Array[String] = []
		if group != "":
			path.append(group)
		if sub != "":
			path.append(sub)
		var parts := short.split("/")
		for i in parts.size() - 1:
			path.append(parts[i].capitalize())
		out.append({"name": n, "label": parts[-1].capitalize(), "category": category, "path": path,
				"type": int(p.type)})
	return out


## Where the inspector shows what each track of a binding keys, for the outliner's class rows
## (rows.gd groups_fn): {order: [classes, the inspector's order: the node's own class first],
## of: {track: [class, group, ...]}}. info: entries(node). A Property track sits in its property's
## groups; Transform and Visibility are the group themselves, right under their class; another type
## where its registration says (`inspector`, "Class/Group"), when the node has that class. The
## others (Event, Attach ...) key nothing the inspector shows: left out.
static func track_groups(info: Array, tracks: Array) -> Dictionary:
	return groups_at(places_of(info), tracks)


## {order: [classes], places: {property: [class, group, ...]}} of entries(): the part of
## track_groups() that does not depend on the tracks (the outliner keeps it per node).
static func places_of(info: Array) -> Dictionary:
	var order: Array = []
	var places := {}
	for e in info:
		if not order.has(e.category):
			order.push_front(e.category)
		places[e.name] = [e.category] + e.path
	return {"order": order, "places": places}


## track_groups() from places_of().
static func groups_at(at_places: Dictionary, tracks: Array) -> Dictionary:
	var order: Array = at_places.order
	var places: Dictionary = at_places.places
	var of := {}
	for t in tracks:
		if t == null:
			continue
		var path: Array = []
		if t is CinePropertyTrack:
			path = places.get(String(t.property).get_slice(":", 0), [])
		elif t is CineTransformTrack:
			path = places.get("position", []).slice(0, 1)
		elif t is CineVisibilityTrack:
			path = places.get("visible", []).slice(0, 1)
		else:
			var at := str(CineRegistry.track_info(t.type_name()).get("inspector", ""))
			if at != "" and order.has(at.get_slice("/", 0)):
				path = Array(at.split("/"))
		if not path.is_empty() and path[0] != "":
			of[t] = path
	return {"order": order, "of": of}


## The class of the node itself, as entries() names its category: its script's class_name (the file
## name without one), else its built-in class.
static func own_class(obj: Object) -> String:
	if obj == null:
		return ""
	var script := obj.get_script() as Script
	if script == null:
		return obj.get_class()
	return category_name(script.resource_path.get_file(), script.resource_path)


## The last part of label(): the property's own name, under its class rows.
static func short_label(obj: Object, property: String) -> String:
	return last_part(label(obj, property))


static func last_part(text: String) -> String:
	return text.get_slice(SEP, text.get_slice_count(SEP) - 1)


## A script category is named after its file ("character_rig.gd", hint_string: the script path);
## the inspector shows its class_name ("CharacterRig") when it has one, so do the same.
static func category_name(name: String, hint: String) -> String:
	if not hint.begins_with("res://") or not ResourceLoader.exists(hint):
		return name
	var script := load(hint) as Script
	if script != null and script.get_global_name() != &"":
		return String(script.get_global_name())
	return name


## Row text of a property path as the inspector names it: "light_energy" -> "Light > Energy",
## "position:x" -> "Transform > Position:x". Without the object (or when it has no such property)
## the name is only capitalized.
static func label(obj: Object, property: String) -> String:
	return label_in(entries(obj), property)


## label() from entries().
static func label_in(info: Array, property: String) -> String:
	var base := property
	var tail := ""
	var i := property.find(":")
	if i > 0:
		base = property.substr(0, i)
		tail = property.substr(i)
	for e in info:
		if e.name == base:
			var parts: Array = e.path.duplicate()
			parts.append(e.label)
			return SEP.join(PackedStringArray(parts)) + tail
	return plain_label(property)


## A plain property reads as in the inspector ("color" -> "Color"), a sub path stays as typed.
static func plain_label(property: String) -> String:
	if property.contains(":"):
		return property
	return property.get_slice("/", property.get_slice_count("/") - 1).capitalize()
