@tool
extends EditorContextMenuPlugin
## Entries in the FileSystem dock's context menu (DESIGN_EDITOR 2.1): "Open in Sequencer" on a sequence
## file, "Cine Sequence..." under Create New. One instance per slot. Editor only, no class_name.

const SequenceFiles := preload("res://addons/cine_sequencer/editor/sequence_files.gd")

## The sequencer panel (duck typed): open_file_in_sequencer(path), new_sequence_dialog(folder).
var panel: Object
## True for the instance in the Create New submenu.
var create := false


func _popup_menu(paths: PackedStringArray) -> void:
	if panel == null:
		return
	if create:
		add_context_menu_item("Cine Sequence...", _on_create, SequenceFiles.icon())
	elif paths.size() == 1 and SequenceFiles.is_sequence_file(paths[0]):
		add_context_menu_item("Open in Sequencer", _on_open, SequenceFiles.icon())


func _on_open(paths: PackedStringArray) -> void:
	if not paths.is_empty():
		panel.open_file_in_sequencer(paths[0])


func _on_create(paths: PackedStringArray) -> void:
	panel.new_sequence_dialog(SequenceFiles.folder_of(paths))
