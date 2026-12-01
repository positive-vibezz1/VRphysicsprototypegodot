class_name PhysicsHand
extends RigidBody3D
## A hand body pulled toward the tracked controller pose by a PD controller, with the force and torque capped.
## Whatever it holds hangs on a joint, so its weight sags the hand and its recoil throws the hand around.
##
## Damping follows the carried mass, and stiffness is capped per axis to what the tick rate can integrate, so
## the hand stays stable from an empty palm to a loaded AR.

## Grip squeeze hysteresis.
const GRIP_ON := 0.6
const GRIP_OFF := 0.4
const TRIGGER_FINGER_REST := 0.4
## Surfaces with this collision layer can be gripped and climbed.
const CLIMBABLE_LAYER := 1024
## Largest stiffness * dt^2 / inertia that stays well damped in Jolt's semi-implicit integration.
const MAX_STEP_STIFFNESS := 0.4
## A controller changing speed by more than this in one tick lost tracking and found it again, it isn't an arm.
const MOST_ARM_CHANGE := 3.0
const MOST_WRIST_CHANGE := 30.0
## Just under Jolt's 47 rad/s limit, which is what keeps a free gun's parts from flying apart at 72 Hz. Past it a very fast
## wrist in bullet time falls behind and the arm's own torque catches it up. Handing out more than the body can take
## would come back as a spin the wrong way when the wrist stops.
const MOST_SPIN := 45.0
## What closes on something when a hand grips it: the fingers. Slower than this still makes a sound, since a hold
## taken with the hand at rest still has the fingers moving.
const FINGERS_MASS := 0.05
const SLOWEST_GRIP := 1.0

## Arm stiffness with an empty hand. The tick rate may cap it.
@export var linear_stiffness := 5000.0
## Carrying this much mass halves the stiffness. Nothing pushes back on the real hand, so a heavy gun has to
## read through how far it lags and sags behind the controller.
@export var arm_softening_mass := 0.6
@export var max_force := 350.0
## A wrist: a loaded AR held by the grip alone droops several degrees, a pistol hardly at all.
@export var angular_stiffness := 40.0
@export var max_torque := 15.0
## Under 1 so a heavy gun carries on a little when the hand stops, instead of stopping dead.
@export var damping_ratio := 0.7
## With both hands on one body the wrist gives way to the support hand, so the gun points along the hands.
@export var two_hand_wrist_scale := 0.25
## Past this distance from the controller the hand lets go and jumps back.
@export var max_separation := 0.7
## The visible hand. Its fingers follow the grip and trigger.
@export var model_scene: PackedScene
## Force a fully squeezed trigger puts on the gun's trigger, about 10 lb.
@export var max_finger_force := 45.0
@export var is_left := false
## Pointing at a gun or magazine this close shows a laser, and squeezing brings it to the hand.
@export var remote_grab_range := 1.5
## How far off the pointing direction still counts as pointing at it.
@export var remote_grab_cone := 8.0
## How close to a climbable surface a squeeze takes hold of it. Covers the palm to the fingertips.
@export var hold_reach := 0.15
## Where this hand draws a full magazine for the gun in the other hand.
@export var pouch: MagPouch

var controller: XRController3D
var other_hand: PhysicsHand
var held: GrabPoint
## What pointing would pick up right now.
var remote_target: GrabPoint
## Hanging on a climbable surface. The hand stays on it, and the player pulls the body around it.
var climbing := false
## Where the controller was when it took hold.
var climb_point := Vector3.ZERO
## World velocity of the controller, set by the player.
var controller_velocity := Vector3.ZERO
## Poses and inputs for this tick, set by the player (or a test).
var target := Transform3D.IDENTITY
## World pointing direction. Zero means the way the fingers point.
var aim_direction := Vector3.ZERO
var input_grip := 0.0
var input_trigger := 0.0
var input_mag_release := false
var input_bolt_release := false
var input_fire_mode := false

var _fingers: AnimationTree
var _model: Node3D
var _model_base := Transform3D.IDENTITY
## How far the visible hand sits from the tracked controller pose, set by the player's hand fit.
var _fit := Transform3D.IDENTITY
var _joint: Joint3D
## Inertia of hand and held parts about the palm, along the held body's axes. Set when grabbing.
var _carried_inertia := Vector3.ZERO
var _previous_goal := Transform3D.IDENTITY
var _previous_velocity := Vector3.ZERO
var _previous_spin := Vector3.ZERO
## The controller's velocity and spin on the tick before, and how much of them the hand has been handed so far.
var _last_velocity := Vector3.ZERO
var _last_spin := Vector3.ZERO
## Where this body should sit relative to the controller. A support hand snaps away from the controller to its
## spot on the gun, and keeps that offset so grabbing doesn't yank the gun back toward the controller.
var _hold_offset := Transform3D.IDENTITY
var _target_valid := false
var _grip_armed := true
var _was_mag_release := false
var _was_bolt_release := false
var _was_fire_mode := false
var _was_over_holster := false

@onready var _laser: MeshInstance3D = $Laser


func _ready() -> void:
	body_entered.connect(_on_touched)
	if model_scene:
		_model = model_scene.instantiate()
		add_child(_model)
		_model_base = _model.transform
		_fingers = _model.get_node("AnimationTree")


## Moves the visible hand relative to the controller. What it picks up goes into the visible hand too.
func set_fit(fit: Transform3D) -> void:
	_fit = fit
	if _model:
		_model.transform = fit * _model_base


func set_target(pose: Transform3D) -> void:
	target = pose
	if not _target_valid:
		_target_valid = true
		_previous_goal = pose
		global_transform = pose


func _physics_process(delta: float) -> void:
	if climbing:
		# The arm couldn't keep up, or the body got stopped by something: the grip fails.
		if target.origin.distance_to(climb_point) > max_separation:
			DebugLog.event("hand", "%s lost its grip on the hold, %.2f m from the controller" % [_label(), target.origin.distance_to(climb_point)])
			let_go_of_hold()
	elif _target_valid:
		_track(delta)
	_update_remote_target()
	# A tick in the palm on reaching a holstered gun, since nothing else says the hand has found it.
	var over_holster := not held and not climbing and Holster.grip_near(global_position) != null
	if over_holster and not _was_over_holster:
		_pulse(0.25, 0.02)
	_was_over_holster = over_holster
	_update_grab()
	_update_held_controls()
	if _fingers:
		_fingers.set("parameters/Grip/blend_amount", held.finger_closure if held else input_grip)
		# On a firing grip the index finger rests on the trigger instead of pointing over the slide.
		var on_trigger := held != null and held.owner is Gun and held == (held.owner as Gun).grip
		_fingers.set("parameters/Trigger/blend_amount", lerpf(TRIGGER_FINGER_REST, 1.0, input_trigger) if on_trigger else input_trigger)


func _track(delta: float) -> void:
	var state := PhysicsServer3D.body_get_direct_state(get_rid())
	var goal := target * _hold_offset
	var to_target := goal.origin - state.transform.origin
	if to_target.length() > max_separation:
		DebugLog.event("hand", "%s fell %.2f m behind the controller and jumped back" % [_label(), to_target.length()])
		release()
		global_transform = target
		state.linear_velocity = Vector3.ZERO
		state.angular_velocity = Vector3.ZERO
		_previous_goal = target
		_previous_velocity = Vector3.ZERO
		_previous_spin = Vector3.ZERO
		_last_velocity = Vector3.ZERO
		_last_spin = Vector3.ZERO
		return

	var target_velocity := (goal.origin - _previous_goal.origin) / delta
	var target_rotation := goal.basis.get_rotation_quaternion()
	var target_spin := _rotation_vector(target_rotation * _previous_goal.basis.get_rotation_quaternion().inverse()) / delta
	_keep_up(target_velocity, target_spin)

	# The real length of a tick and not delta, which bullet time shortens, so slowing time doesn't change the arm.
	var tick := 1.0 / Engine.physics_ticks_per_second
	var carried := 0.0
	if held:
		carried = held.owner.held_mass() if held.mode == GrabPoint.Mode.SNAP else held.body.mass

	var total_mass := mass + carried
	var stiffness := linear_stiffness / (1.0 + carried / arm_softening_mass)
	var pull := minf(stiffness, MAX_STEP_STIFFNESS * total_mass / (tick * tick))
	var damping := 2.0 * damping_ratio * sqrt(pull * total_mass)
	var force := pull * to_target + damping * (target_velocity - state.linear_velocity)
	apply_central_force(force.limit_length(max_force))

	var current_rotation := state.transform.basis.get_rotation_quaternion()
	var angle_error := _rotation_vector(target_rotation * current_rotation.inverse())
	var spin_error := target_spin - state.angular_velocity
	# Work along the held body's axes: a long AR is much harder to pitch than to roll.
	var axes := held.body.global_basis if held else state.transform.basis
	var angle_along := axes.inverse() * angle_error
	var spin_along := axes.inverse() * spin_error
	var wrist := angular_stiffness * (two_hand_wrist_scale if _is_steered() else 1.0)
	var torque := Vector3(
		_axis_torque(angle_along.x, spin_along.x, wrist, inertia.x + _carried_inertia.x, tick),
		_axis_torque(angle_along.y, spin_along.y, wrist, inertia.y + _carried_inertia.y, tick),
		_axis_torque(angle_along.z, spin_along.z, wrist, inertia.z + _carried_inertia.z, tick)
	)
	apply_torque((axes * torque).limit_length(max_torque))

	_previous_goal = goal


## In bullet time the controller still moves in real time, which in the world's slowed time is far faster than any arm:
## 1 / time_scale the speed and 1 / time_scale^2 the acceleration. Forces that big would throw a slide out of battery
## just from waving the gun around. So this hands out the extra as a change of velocity to everything held, as one
## rigid piece that can't feel it. What's left for the arm's capped force is the same acceleration as at normal speed,
## so the weight still sags and a recoil still throws the hand just as far, only in slow motion.
func _keep_up(velocity: Vector3, spin: Vector3) -> void:
	var slowness := Engine.time_scale
	var extra := 1.0 - slowness * slowness
	# Poses come once a rendered frame, and frames don't line up with ticks: a tick that sees no new pose reads as a
	# dead stop and the next as twice the speed. Over two ticks that averages out to what the arm did. What's left is
	# taken up no faster than an arm changes speed, so tracking that jumps and comes back moves the hand a few
	# centimeters instead of throwing it, and nothing is ever dropped: a change let go of here would leave the hand
	# that much speed short for good, a long way behind a fast reach.
	var change := ((velocity + _last_velocity) * 0.5 - _previous_velocity).limit_length(MOST_ARM_CHANGE / slowness)
	var spin_change := ((spin + _last_spin) * 0.5).limit_length(MOST_SPIN) - _previous_spin
	spin_change = spin_change.limit_length(MOST_WRIST_CHANGE / slowness)
	_last_velocity = velocity
	_last_spin = spin
	_previous_velocity += change
	_previous_spin += spin_change
	if extra <= 0.0:
		return
	var linear := change * extra
	var turn := spin_change * extra
	var pivot := global_position
	if _is_steered():
		# Each hand swings the gun about the other, and they share what's along the line between them.
		var reach := pivot - other_hand.global_position
		var along := reach.normalized()
		turn = reach.cross(linear) / reach.length_squared() + along * along.dot(turn) * 0.5
		linear = along * along.dot(linear) * 0.5
		pivot = other_hand.global_position
	elif held and held.mode == GrabPoint.Mode.SUPPORT:
		# The firing hand carries a spot too close to it to steer by.
		return
	shift_velocity(self, linear, turn, pivot)
	if held and held.mode != GrabPoint.Mode.PIN:
		held.owner.shift_velocity(linear, turn, pivot)
		if other_hand and other_hand.held and other_hand.held.owner == held.owner and other_hand.held.mode != GrabPoint.Mode.PIN:
			shift_velocity(other_hand, linear, turn, pivot)


## Adds to a body's velocity as a part of something rigid that speeds up by linear and turns by turn about the pivot.
static func shift_velocity(body: RigidBody3D, linear: Vector3, turn: Vector3, pivot: Vector3) -> void:
	var state := PhysicsServer3D.body_get_direct_state(body.get_rid())
	state.linear_velocity += linear + turn.cross(state.transform * state.center_of_mass_local - pivot)
	state.angular_velocity += turn


## Grabbing happens on the squeeze, so a hand still squeezing after a magazine clicks home grabs nothing else.
func _update_grab() -> void:
	if input_grip < GRIP_OFF:
		_grip_armed = true
		release()
		let_go_of_hold()
	elif input_grip > GRIP_ON and _grip_armed:
		_grip_armed = false
		if not held:
			_grab_nearest()


func _update_held_controls() -> void:
	var gun: Gun = held.owner as Gun if held else null
	var on_grip := gun != null and held == gun.grip
	if on_grip:
		gun.finger_force = input_trigger * max_finger_force
		if input_mag_release and not _was_mag_release:
			gun.release_magazine()
		var released := input_bolt_release and not _was_bolt_release and gun.release_locked_bolt()
		var changed := input_fire_mode and not _was_fire_mode and not released and gun.cycle_fire_mode()
		if released or changed:
			_pulse(0.3, 0.02)
	_was_mag_release = input_mag_release
	_was_bolt_release = input_bolt_release
	_was_fire_mode = input_fire_mode


func _grab_nearest() -> void:
	var point := _nearest_point()
	if not point:
		point = Holster.grip_near(global_position)
	if not point and pouch:
		point = pouch.draw(self)
	if not point and _take_hold():
		return
	if not point:
		point = remote_target
	if point:
		grab(point)


## Grips a climbable surface if one is in reach. Only runs on a squeeze, so it may allocate.
func _take_hold() -> bool:
	var reach := SphereShape3D.new()
	reach.radius = hold_reach
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = reach
	query.transform = Transform3D(Basis.IDENTITY, global_position)
	query.collision_mask = CLIMBABLE_LAYER
	var holds := get_world_3d().direct_space_state.intersect_shape(query, 1)
	if holds.is_empty():
		return false
	_grip_sound(holds[0]["collider"])
	climbing = true
	climb_point = target.origin
	freeze = true
	DebugLog.event("hand", "%s took hold of a surface" % _label())
	_pulse(0.5, 0.03)
	return true


func let_go_of_hold() -> void:
	if climbing:
		climbing = false
		freeze = false
		_previous_goal = target
		_previous_velocity = controller_velocity
		_previous_spin = Vector3.ZERO
		_last_velocity = controller_velocity
		_last_spin = Vector3.ZERO


func _nearest_point() -> GrabPoint:
	var best: GrabPoint
	var best_distance := 0.0
	for point: GrabPoint in GrabPoint.all:
		if not point.enabled or point.holder:
			continue
		var distance := point.reach_distance(global_position)
		if distance < best_distance:
			best = point
			best_distance = distance
	return best


## Looks for the gun or magazine the hand points at, and draws the laser to it. Only whole objects: the parts
## of a gun that need a hand on them, like the slide, are only reachable in person.
func _update_remote_target() -> void:
	remote_target = null
	if not held and not climbing and not _nearest_point() and not Holster.grip_near(global_position) and not (pouch and pouch.can_draw(self)):
		var pointing := aim_direction if aim_direction != Vector3.ZERO else -global_basis.y
		var best := cos(deg_to_rad(remote_grab_cone))
		for point: GrabPoint in GrabPoint.all:
			# A frozen gun is in a holster, which a hand reaches into in person.
			if point.mode != GrabPoint.Mode.SNAP or not point.enabled or point.holder or point.body.freeze:
				continue
			var offset := point.global_position - global_position
			var distance := offset.length()
			if distance > remote_grab_range or distance < 0.001:
				continue
			var alignment := offset.dot(pointing) / distance
			if alignment > best:
				best = alignment
				remote_target = point
	_laser.visible = remote_target != null
	if remote_target:
		Grapple.stretch_line(_laser, global_position, remote_target.global_position)


func grab(point: GrabPoint) -> void:
	DebugLog.event("hand", "%s grabbed %s %s from %.2f m, %.2f kg" % [_label(), point.owner.name, point.name, global_position.distance_to(point.global_position), point.owner.held_mass()])
	_grip_sound(point.body)
	if point.owner is Gun:
		Holster.draw(point.owner)
	held = point
	point.holder = self
	if point.mode == GrabPoint.Mode.SNAP:
		point.snap_to(global_transform * _fit, is_left)
		_joint = Generic6DOFJoint3D.new()
	elif point.mode == GrabPoint.Mode.SUPPORT:
		global_transform = point.palm_transform(is_left) * _fit.affine_inverse()
		linear_velocity = point.body.linear_velocity
		angular_velocity = point.body.angular_velocity
		_hold_offset = target.affine_inverse() * global_transform
		_previous_goal = global_transform
		_joint = Generic6DOFJoint3D.new()
	else:
		_joint = PinJoint3D.new()
	add_child(_joint)
	_joint.global_position = global_position
	_joint.node_a = _joint.get_path_to(self)
	_joint.node_b = _joint.get_path_to(point.body)
	_carried_inertia = point.carried_inertia(global_position)
	_notify_owner(point)
	if point.owner is Gun:
		var gun: Gun = point.owner
		gun.shot_fired.connect(_on_shot_fired)
		gun.bolt_stopped.connect(_on_bolt_stopped)
		gun.surface_hit.connect(_on_gun_touched)


func release() -> void:
	if not held:
		return
	var point := held
	DebugLog.event("hand", "%s let go of %s" % [_label(), point.owner.name])
	held = null
	point.holder = null
	_joint.queue_free()
	_joint = null
	_carried_inertia = Vector3.ZERO
	_previous_goal = target * _hold_offset
	_hold_offset = Transform3D.IDENTITY
	_notify_owner(point)
	if point.owner is Gun:
		var gun: Gun = point.owner
		gun.shot_fired.disconnect(_on_shot_fired)
		gun.bolt_stopped.disconnect(_on_bolt_stopped)
		gun.surface_hit.disconnect(_on_gun_touched)
		# Only the hand on the grip puts a gun away, and only once nothing else holds it.
		var still_held := other_hand and other_hand.held and other_hand.held.owner == gun
		if point == gun.grip and not still_held and Holster.stow(gun):
			_pulse(0.3, 0.02)


## Swaps a rigid hold for a pin, when something else (magazine rails) takes over the orientation.
func regrab_as_pin() -> void:
	_joint.queue_free()
	_carried_inertia = Vector3.ZERO
	_joint = PinJoint3D.new()
	add_child(_joint)
	_joint.global_position = global_position
	_joint.node_a = _joint.get_path_to(self)
	_joint.node_b = _joint.get_path_to(held.body)


func _is_steered() -> bool:
	if not held or not other_hand or not other_hand.held or other_hand.held.body != held.body:
		return false
	return held.steers or other_hand.held.steers


func _notify_owner(point: GrabPoint) -> void:
	if point.owner is Gun:
		(point.owner as Gun).grab_changed()


func _on_shot_fired(shot: GasSim.Shot, _strike_energy: float) -> void:
	var gun: Gun = held.owner
	_pulse(shot.breech_impulse / 7.0, gun.haptic_duration, gun.haptic_frequency)


func _on_bolt_stopped(impulse: float) -> void:
	var gun: Gun = held.owner
	_pulse(impulse / 2.5, 0.015, gun.haptic_frequency)


func _on_gun_touched(speed: float) -> void:
	_pulse(speed / 3.0, 0.03)


## The real hand meets nothing when the virtual one does, so a touch has to come through the controller.
func _on_touched(body: Node) -> void:
	var speed := linear_velocity.length()
	if speed > 0.1:
		_pulse(clampf(speed * 0.5, 0.1, 0.6), 0.02)
		if DebugLog.due(&"hand_touch", 0.25):
			DebugLog.event("hand", "%s hit %s at %.1f m/s" % [_label(), body.name, speed])


func _grip_sound(on: Object) -> void:
	Sounds.pool.soft_hit(global_position, Sounds.Surface.HAND, FINGERS_MASS, mass, maxf(linear_velocity.length(), SLOWEST_GRIP), on)


func _pulse(amplitude: float, duration: float, frequency := 0.0) -> void:
	if controller:
		# A thump lasts as long as what caused it, which takes longer in bullet time.
		controller.trigger_haptic_pulse(&"haptic", frequency, clampf(amplitude, 0.0, 1.0), duration / Engine.time_scale, 0.0)


func _label() -> String:
	return "left hand" if is_left else "right hand"


func _axis_torque(angle: float, spin: float, stiffness: float, axis_inertia: float, delta: float) -> float:
	var k := minf(stiffness, MAX_STEP_STIFFNESS * axis_inertia / (delta * delta))
	return k * angle + 2.0 * damping_ratio * sqrt(k * axis_inertia) * spin


## Rotation vector (axis * angle) of the shortest path of a quaternion.
static func _rotation_vector(q: Quaternion) -> Vector3:
	var shortest := -q if q.w < 0.0 else q
	var sine := Vector3(shortest.x, shortest.y, shortest.z)
	var length := sine.length()
	if length < 1.0e-6:
		return sine * 2.0
	return sine * (2.0 * atan2(length, shortest.w) / length)
