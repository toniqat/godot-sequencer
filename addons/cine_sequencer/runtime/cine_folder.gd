@tool
class_name CineFolder
extends Resource
## A folder of the editor's outliner (CineSequence.folders): groups top level bindings, master
## tracks and other folders. Its enable state reaches playback (CineEvaluator.is_on); the rest is
## for the editor only.

@export var name: String = "Folder"
## Tint of the folder icon and its row. Alpha 0: the default colour.
@export var color: Color = Color(0, 0, 0, 0)
## False: every track in this folder and in the folders below it is off (as CineBinding.enabled).
@export var enabled: bool = true
## Editor only: nothing in this folder and in the folders below it can be edited.
@export var locked: bool = false
## Top level bindings (CineBinding) and master tracks (CineTrack) in it. They stay in
## CineSequence.bindings / master_tracks, which also give their order.
@export var items: Array = []
## Folders in this one (CineFolder), in display order. Not a typed array of its own class: see
## CineBinding.children.
@export_custom(PROPERTY_HINT_TYPE_STRING, "24/17:CineFolder") var folders: Array = []


static func make(folder_name: String) -> CineFolder:
	var f := CineFolder.new()
	f.name = folder_name
	return f


## This folder and every folder below it (depth first).
func with_below() -> Array:
	var out: Array = [self]
	for f in folders:
		if f != null:
			out.append_array(f.with_below())
	return out
