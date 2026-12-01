class_name MagPouch
extends BodySpot
## A pouch at the front of the belt. An empty hand squeezing in it draws a full magazine for the gun in the other
## hand, as a real one with its weight. Which one is up to the gun: its MagWell names the magazine that fits it, so a
## new gun needs nothing added here. Drawn magazines are pooled for each kind: once a pool is full, the oldest one lying
## at rest somewhere is refilled and drawn again, so the count of bodies stays bounded.

## Magazines of each kind drawn before the oldest is reused.
@export var pool_size := 6

## Drawn magazines of each kind, oldest first.
var _drawn: Dictionary[PackedScene, Array] = {}


## Whether a squeeze of this hand would draw a magazine now. Cheap enough to ask every tick.
func can_draw(hand: PhysicsHand) -> bool:
	var gun := _gun_for(hand)
	return gun != null and gun.mag_well.magazine_scene != null and in_reach(hand.global_position)


## A full magazine for the other hand's gun, at the hand for it to grab, or null if this hand can't draw one.
func draw(hand: PhysicsHand) -> GrabPoint:
	if not can_draw(hand):
		return null
	var scene := _gun_for(hand).mag_well.magazine_scene
	var mag := _take(scene)
	mag.refill()
	DebugLog.event("hand", "%s hand drew %s from the pouch, %d of that kind out" % ["left" if hand.is_left else "right", mag.name, _drawn[scene].size()])
	return mag.grab_point


func _gun_for(hand: PhysicsHand) -> Gun:
	if hand.held or not hand.other_hand or not hand.other_hand.held:
		return null
	return hand.other_hand.held.owner as Gun


## Only on a squeeze, so it may allocate.
func _take(scene: PackedScene) -> Magazine:
	var drawn: Array = _drawn.get_or_add(scene, [])
	if drawn.size() >= pool_size:
		# Not one held, seated in a gun, or still moving, which could be on its way into one.
		for mag: Magazine in drawn:
			if mag.sleeping and mag.grab_point.enabled and not mag.grab_point.holder:
				drawn.erase(mag)
				drawn.append(mag)
				return mag
	var mag: Magazine = scene.instantiate()
	mag.position = global_position
	# Beside the player in the world, so the range reset clears them with everything else.
	(owner.get_parent() if owner else get_parent()).add_child(mag, true)
	drawn.append(mag)
	return mag
