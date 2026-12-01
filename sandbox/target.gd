class_name Target
extends RigidBody3D
## Something to shoot at. Jolt already lets a bullet push it like any other body; this hears about each bullet that hits
## it, counts it, and lights the target up for a moment, so a hit shows at 50 m where the swing of a plate can't be seen.
## Put it on a body on layer 10 with the bullet layer (7) in its mask, or bullets pass on their momentum to nothing.

## A bullet hit this, and its contact took this much energy out of it, in J.
signal hit(energy: float)

## The mesh that lights up when hit. It gets its own copy of its material, so targets sharing one flash one at a time.
@export var flash_mesh: MeshInstance3D
@export var flash_color := Color(1.0, 0.8, 0.35)
## Seconds the flash takes to fade, in world time.
@export var flash_time := 0.35

var hits := 0
var last_energy := 0.0

var _material: StandardMaterial3D
var _glow := 0.0


func _ready() -> void:
	Ballistics.pool.bullet_hit.connect(_on_bullet_hit)
	set_process(false)
	if flash_mesh:
		_material = flash_mesh.get_active_material(0).duplicate()
		flash_mesh.set_surface_override_material(0, _material)
		# Always on and dark, since turning emission on later compiles a shader in the middle of a shot.
		_material.emission_enabled = true
		_material.emission = flash_color
		_material.emission_energy_multiplier = 0.0


func _process(delta: float) -> void:
	_glow = maxf(_glow - delta / flash_time, 0.0)
	_material.emission_energy_multiplier = 3.0 * _glow
	set_process(_glow > 0.0)


func _on_bullet_hit(collider: Object, energy: float) -> void:
	if collider != self:
		return
	hits += 1
	last_energy = energy
	hit.emit(energy)
	if _material:
		_glow = 1.0
		set_process(true)
