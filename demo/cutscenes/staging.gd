extends RefCounted
## Where things stand in the demo world. Shared by the world, the code cutscene and the sequence
## builders, so the two versions of cutscene A stage the same shot.

const HERO_START := Vector3(-2.5, 0, 1.8)
const ITEM_POS := Vector3(1.6, 0.12, -1.2)
## Where the hero stands to pick the item up.
const ITEM_SPOT := Vector3(1.6, 0, -0.6)
const FRIEND_POS := Vector3(3.3, 0, -0.1)
const FRIEND_YAW := 75.0
## Game camera: fixed offset from the hero, looking at its chest.
const GAME_CAM_OFFSET := Vector3(0, 2.6, 5.0)
const GAME_CAM_LOOK := Vector3(0, 1.0, 0)
const GAME_CAM_FOV := 60.0

## Cutscene A: one wide shot.
const PICKUP_CAM_POS := Vector3(-0.6, 2.1, 5.6)
const PICKUP_CAM_LOOK := Vector3(0.4, 0.8, -0.5)
const PICKUP_CAM_FOV := 45.0

## Cutscene B: a slow dolly between two positions, looking between the two characters.
const DUET_CAM_FROM := Vector3(0.6, 1.5, 2.9)
const DUET_CAM_TO := Vector3(3.6, 1.7, 2.6)
const DUET_LOOK := Vector3(2.45, 1.25, -0.35)
const DUET_CAM_FOV := 40.0


static func look(from: Vector3, at: Vector3) -> Transform3D:
	return Transform3D(Basis(), from).looking_at(at, Vector3.UP)


static func game_camera_xf(hero_pos: Vector3) -> Transform3D:
	return look(hero_pos + GAME_CAM_OFFSET, hero_pos + GAME_CAM_LOOK)


## Yaw (degrees) that turns a character at `from` to face `to` (characters face -Z).
static func yaw_to(from: Vector3, to: Vector3) -> float:
	var d := to - from
	return rad_to_deg(atan2(-d.x, -d.z))
