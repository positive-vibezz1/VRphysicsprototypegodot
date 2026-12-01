class_name Bullet
extends RigidBody3D
## Pooled projectile with real mass. Jolt carries it and hands its momentum to whatever it hits.

const LIFETIME := 4.0
const MIN_TRACER_LENGTH := 0.05
const MIN_TRACER_WIDTH := 0.003
## A bullet that comes out of a contact with this share of its speed only grazed what it hit, and flies on. Jolt takes
## out the speed into the surface and friction on top of it, so this is about 15 degrees off a hard surface, which is
## where real bullets stop skipping off concrete and steel and start breaking up on them.
const RICOCHET_SHARE := 0.7
## Slower than this it's spent: under 10 J from a 9 mm, and not worth following around the floor.
const SPENT_SPEED := 50.0

## How wide the near end of the tracer looks from the player, in radians. About 4 pixels on a headset: the bullet itself
## is under a pixel past a couple of meters, and a line that thin breaks up into specks with no antialiasing.
@export var tracer_angle := 0.003

## 0.5 Cd A / m. Times the kg/m2 of whatever it went through, this is how much of its speed is gone.
var _drag_factor := 0.0
var _age := 0.0
var _arriving_velocity := Vector3.ZERO
var _launched_from := Vector3.ZERO
## Where the streak starts: the muzzle, or the last thing it skipped off.
var _streak_from := Vector3.ZERO
## What it was touching on the last tick, so sliding along something is one hit and not one a tick.
var _touching: Object
var _last_position := Vector3.ZERO
var _launch_direction := Vector3.ZERO
var _in_liquid := false

@onready var _tracer: Node3D = $Tracer


func launch(cartridge: CartridgeSpec, from: Vector3, velocity: Vector3) -> void:
	process_mode = Node.PROCESS_MODE_INHERIT
	visible = true
	mass = cartridge.bullet_mass
	_drag_factor = 0.5 * cartridge.drag_coefficient * cartridge.bore_area() / cartridge.bullet_mass
	_age = 0.0
	_in_liquid = false
	_launched_from = from
	_streak_from = from
	_touching = null
	_last_position = from
	_launch_direction = velocity.normalized()
	var up := Vector3.UP if absf(velocity.normalized().y) < 0.99 else Vector3.RIGHT
	global_transform = Transform3D(Basis.looking_at(velocity, up), from)
	linear_velocity = velocity
	_arriving_velocity = velocity
	angular_velocity = Vector3.ZERO
	_show_tracer(velocity.length())


func park() -> void:
	process_mode = Node.PROCESS_MODE_DISABLED
	visible = false


func _physics_process(_delta: float) -> void:
	_show_tracer(linear_velocity.length())


## A streak over the path it just covered, which is what the eye sees of something this fast. It runs back from the
## bullet and no further than the muzzle, so it shows where the bullet really is at every frame.
func _show_tracer(speed: float) -> void:
	var path := speed * Engine.time_scale / Engine.physics_ticks_per_second
	var length := clampf(path, MIN_TRACER_LENGTH, maxf(global_position.distance_to(_streak_from), MIN_TRACER_LENGTH))
	var camera := get_viewport().get_camera_3d()
	var width := MIN_TRACER_WIDTH
	if camera:
		var tail := global_position + global_basis.z * length
		width = maxf(width, tail.distance_to(camera.global_position) * tracer_angle)
	_tracer.scale = Vector3(width, width, length)


## At 10 m a tick a bullet could cross a whole box of water between ticks, so this goes by its path and not a point.
func _splash(from: Vector3, to: Vector3, speed: float) -> void:
	var was_in_liquid := _in_liquid
	_in_liquid = false
	for volume: MediumVolume in MediumVolume.all:
		if volume.medium.is_liquid and volume.path_length(from, to) > 0.0:
			_in_liquid = true
			if not was_in_liquid:
				Sounds.pool.impact_on.call_deferred(
					volume, volume.entry_point(from, to), 0.5 * mass * speed * speed, speed, mass, Sounds.Surface.METAL
				)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if state.get_contact_count() > 0:
		var collider := state.get_contact_collider_object(0)
		var speed_left := state.linear_velocity.length()
		var glanced := speed_left > SPENT_SPEED and speed_left >= RICOCHET_SHARE * _arriving_velocity.length()
		if collider != _touching or not glanced:
			# The contact is already solved here, so what it took out of the bullet is what it gave the target.
			var energy := 0.5 * mass * (_arriving_velocity.length_squared() - state.linear_velocity.length_squared())
			if DebugLog.enabled:
				var flown := global_position - _launched_from
				DebugLog.event("hit", "bullet %s %s %.1f m out after %.0f ms, %.1f cm off the line it left on, %.0f to %.0f m/s, %.0f J, %.2f N s" % [
					"skipped off" if glanced else "hit", (collider as Node).name if collider is Node else &"?", flown.length(),
					_age * 1000.0, (flown - _launch_direction * flown.dot(_launch_direction)).length() * 100.0,
					_arriving_velocity.length(), speed_left, energy, mass * (_arriving_velocity - state.linear_velocity).length()
				])
			Ballistics.pool.on_bullet_hit.call_deferred(
				self, state.get_contact_local_position(0), state.get_contact_local_normal(0), collider, energy, not glanced
			)
		_touching = collider
		if not glanced:
			return
		# It points the way it's going now, and the streak starts over from here.
		_streak_from = state.transform.origin
		var up := Vector3.UP if absf(state.linear_velocity.y) < 0.99 * speed_left else Vector3.RIGHT
		state.transform = Transform3D(Basis.looking_at(state.linear_velocity, up), state.transform.origin)
		state.angular_velocity = Vector3.ZERO
	else:
		_touching = null
	_age += state.step
	if _age > LIFETIME:
		park.call_deferred()
		return
	var velocity := state.linear_velocity
	var speed := velocity.length()
	_splash(state.transform.origin, state.transform.origin + velocity * state.step, speed)
	# Quadratic drag makes speed a function of the fluid passed through, dv/dx = -k rho v, so exp() is exact however far
	# a tick goes: 10 m of a rifle bullet's flight can cross a whole box, or end in the water where it should.
	state.linear_velocity = velocity * exp(-_drag_factor * MediumVolume.column(_last_position, state.transform.origin))
	_last_position = state.transform.origin
	_arriving_velocity = state.linear_velocity
