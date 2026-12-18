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
	var base := property
	var tail := ""
	var i := property.find(":")
	if i > 0:
		base = property.substr(0, i)
		tail = property.substr(i)
	for e in entries(obj):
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
