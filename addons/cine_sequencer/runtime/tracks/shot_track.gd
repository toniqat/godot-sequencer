@tool
class_name CineShotTrack
extends CineSubTrack
## A Sub track whose sections are shots (DESIGN_RUNTIME 5): while a section plays, the child's
## Camera Cut track drives the output (it wins over the parent's cuts where it has a cut). Shot
## sections hold takes (params.takes, take_index): the editor's New Take / Switch Take.


func promotes_cuts() -> bool:
	return true
