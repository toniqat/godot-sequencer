@tool
extends EditorInspectorPlugin
## Header over a CineSequence in the inspector (DESIGN_EDITOR 2.1): what is in it, the scene it is
## previewed in, "Open in Sequencer" and "Open with Scene". Editor only, no class_name.

const SequenceFiles := preload("res://addons/cine_sequencer/editor/sequence_files.gd")

## The sequencer panel (duck typed): cmd, saved_scene_of(seq), open_in_sequencer(seq),
## open_with_scene(seq).
var panel: Object


func _can_handle(object: Object) -> bool:
	return panel != null and object is CineSequence


func _parse_begin(object: Object) -> void:
	add_custom_control(Header.new(panel, object))


class Header extends VBoxContainer:
	var panel: Object
	var seq: CineSequence
	var info: Label
	var scene_label: Label
	var open_btn: Button
	var scene_btn: Button

	func _init(panel_: Object, seq_: CineSequence) -> void:
		panel = panel_
		seq = seq_
		info = Label.new()
		info.clip_text = true
		add_child(info)
		scene_label = Label.new()
		scene_label.clip_text = true
		scene_label.mouse_filter = Control.MOUSE_FILTER_PASS
		scene_label.modulate = Color(1, 1, 1, 0.65)
		add_child(scene_label)
		var buttons := HBoxContainer.new()
		add_child(buttons)
		# Bound methods, not lambdas: the inspector can outlive this script (DESIGN_EDITOR 8.2).
		open_btn = Button.new()
		open_btn.text = "Open in Sequencer"
		open_btn.tooltip_text = "Edit this sequence, previewed on the scene open now"
		open_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		open_btn.pressed.connect(panel.open_in_sequencer.bind(seq))
		buttons.add_child(open_btn)
		scene_btn = Button.new()
		scene_btn.text = "Open with Scene"
		scene_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scene_btn.pressed.connect(panel.open_with_scene.bind(seq))
		buttons.add_child(scene_btn)
		refresh()

	func _ready() -> void:
		panel.cmd.edited.connect(refresh)
		if Engine.is_editor_hint():
			EditorInterface.get_inspector().property_edited.connect(_on_property_edited)

	func _on_property_edited(_property: String) -> void:
		refresh()

	func refresh() -> void:
		if not is_instance_valid(panel):
			return
		info.text = SequenceFiles.summary(seq)
		var scene: String = panel.saved_scene_of(seq)
		scene_label.text = "Scene: " + (scene.get_file() if scene != "" else "(none)")
		scene_label.tooltip_text = scene
		scene_btn.disabled = scene == ""
		scene_btn.tooltip_text = "Open %s and edit this sequence on it" % scene if scene != "" \
				else "No scene is saved with this sequence"
