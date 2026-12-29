extends Node3D
## A sequence without a cutscene camera: a door the player opens and closes (DESIGN_RUNTIME 7.3). The
## sequence holds its end state, so it can be played back at any time, and its lock is a gate that the
## player's flag "unlocked" lets it pass.
##
## Enter / Space: open or close (turns the door around while it moves). L: lock or unlock.
## Command line (after --): --quit runs through it once by itself, prints what happens and quits.

@onready var player: CinePlayer = $DoorPlayer
@onready var hint: Label = $HUD/Hint

var _frame := 0
var _auto := false


func _ready() -> void:
	_auto = OS.get_cmdline_user_args().has("--quit")
	player.flags = {&"unlocked": false}
	player.gate_reached.connect(func(g): print("GATE %s t=%.2f: locked" % [g, player.time]))
	player.event.connect(func(n, _args): print("EVENT %s t=%.2f" % [n, player.time]))
	player.finished.connect(func(): print("DOOR %s frame=%d" % ["closed" if player.is_reversed() else "open", _frame]))


func use_door() -> void:
	if player.is_playing():
		player.reverse()
	elif player.is_holding_end() and not player.is_reversed():
		player.play_reverse()
	else:
		player.play()


func toggle_lock() -> void:
	player.flags[&"unlocked"] = not player.flags[&"unlocked"]


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_accept"):
		use_door()
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_L:
		toggle_lock()


func _process(_delta: float) -> void:
	_frame += 1
	hint.text = "Enter: open / close   L: lock (%s)%s" % ["unlocked" if player.flags[&"unlocked"] else "locked",
			"   it is locked" if player.is_waiting_at_gate() else ""]
	if not _auto:
		return
	match _frame:
		1, 100:
			use_door()     # opens (it is locked: waits at the gate), closes
		20:
			toggle_lock()  # goes on by itself
		200:
			get_tree().quit()
