@tool
class_name CinePropertyTrack
extends CineTrack
## Animates one property (or sub property path, "position:x") of the bound object. The value type
## decides the channels: value (float, int, bool, String), x / y (Vector2), x / y / z (Vector3),
## r / g / b / a (Color). bool, int and String use constant interpolation only.

func wants_adapter() -> bool:
	return false   # the node, not the binding's adapter


@export var property: NodePath = NodePath("")
@export var value_type: Variant.Type = TYPE_FLOAT


static func channel_names_for(type: Variant.Type) -> Array:
	match type:
		TYPE_VECTOR2:
			return [&"x", &"y"]
		TYPE_VECTOR3:
			return [&"x", &"y", &"z"]
		TYPE_VECTOR4, TYPE_QUATERNION:
			return [&"x", &"y", &"z", &"w"]
		TYPE_COLOR:
			return [&"r", &"g", &"b", &"a"]
	return [&"value"]


static func channel_type_for(type: Variant.Type) -> CineChannel.ValueType:
	match type:
		TYPE_BOOL:
			return CineChannel.ValueType.BOOL
		TYPE_INT:
			return CineChannel.ValueType.INT
		TYPE_STRING, TYPE_STRING_NAME:
			return CineChannel.ValueType.STRING
	return CineChannel.ValueType.FLOAT


func channels() -> Array:
	var out: Array = []
	for n in channel_names_for(value_type):
		out.append({"name": n, "type": channel_type_for(value_type), "default": 0.0})
	return out


func section_label(_section: CineSection) -> String:
	return String(property)


## "color:a" -> ["color", "a"]: a path that ends in one component of a Color (only Color has the
## sub names r, g, b, a). Anything else gives an empty array. The editor keeps such a path as a
## Color track on the whole property with only that channel keyed: compose() takes the other
## components from the captured value, so the result is the same.
static func color_component(path: String) -> PackedStringArray:
	var i := path.rfind(":")
	if i <= 0:
		return PackedStringArray()
	var comp := path.substr(i + 1)
	if not comp in ["r", "g", "b", "a"]:
		return PackedStringArray()
	return PackedStringArray([path.substr(0, i), comp])


## A Color track is drawn as a gradient: the keyed components, the others from base.
func section_color(section: CineSection, local_t: float, base: Variant) -> Variant:
	if value_type != TYPE_COLOR:
		return null
	var out: Color = base if base is Color else Color.WHITE
	var names := channel_names_for(TYPE_COLOR)
	for i in 4:
		var c: CineChannel = section.channels.get(names[i])
		if c != null and c.key_count() > 0:
			out[i] = c.sample(local_t)
	return out


func capture(target: Object, _ctx: CineContext) -> Variant:
	if target == null or property.is_empty():
		return null
	return target.get_indexed(property)


func restore(target: Object, state: Variant, _ctx: CineContext) -> void:
	if target != null and state != null:
		target.set_indexed(property, state)


func evaluate(_t: float, active: Array, target: Object, ctx: CineContext) -> void:
	if target == null or property.is_empty() or active.is_empty():
		return
	var base: Variant = ctx.pre.get(id)
	if base == null:
		base = target.get_indexed(property)
	var v: Variant = compose(active, base, ctx.prop_scale(String(property)))
	if v != null:
		target.set_indexed(property, v)


## Mixed value of the active sections, components missing in every section taken from base. k:
## the value scale of the property (RUNTIME 5.1, float components only, around 0).
func compose(active: Array, base: Variant, k := 1.0) -> Variant:
	match value_type:
		TYPE_BOOL, TYPE_INT, TYPE_STRING, TYPE_STRING_NAME:
			if not has_channel(active, &"value"):
				return null
			var v: Variant = pick(active, &"value", base)
			if value_type == TYPE_STRING_NAME:
				return StringName(str(v))
			return v
		TYPE_FLOAT:
			if not has_channel(active, &"value"):
				return null
			return mix(active, &"value", float(base) if base != null else 0.0, k)
		TYPE_VECTOR2:
			var b: Vector2 = base if base is Vector2 else Vector2.ZERO
			return Vector2(mix(active, &"x", b.x, k), mix(active, &"y", b.y, k))
		TYPE_VECTOR3:
			var b: Vector3 = base if base is Vector3 else Vector3.ZERO
			return Vector3(mix(active, &"x", b.x, k), mix(active, &"y", b.y, k), mix(active, &"z", b.z, k))
		TYPE_VECTOR4:
			var b: Vector4 = base if base is Vector4 else Vector4.ZERO
			return Vector4(mix(active, &"x", b.x, k), mix(active, &"y", b.y, k), mix(active, &"z", b.z, k),
					mix(active, &"w", b.w, k))
		TYPE_COLOR:
			var b: Color = base if base is Color else Color.WHITE
			return Color(mix(active, &"r", b.r, k), mix(active, &"g", b.g, k), mix(active, &"b", b.b, k),
					mix(active, &"a", b.a, k))
	return null
