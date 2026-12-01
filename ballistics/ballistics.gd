class_name Ballistics
extends Node
## Autoload that owns the pools: bullets, casings, bullet holes and, in children, sounds and fluid drag. Nothing is
## created after startup.

const BULLET_SCENE := "res://ballistics/bullet.tscn"
const CASING_SCENE := "res://ballistics/casing.tscn"
const BULLET_COUNT := 32
const CASING_COUNT := 48
const HOLE_COUNT := 64

signal bullet_hit(collider: Object, energy: float)
signal bullet_fired

static var pool: Ballistics

var _bullets: Array[Bullet] = []
var _casings: Array[Casing] = []
var _holes: Array[MeshInstance3D] = []
var _next_bullet := 0
var _next_casing := 0
var _next_hole := 0


func _ready() -> void:
	pool = self
	add_child(Sounds.new())
	add_child(FluidDrag.new())
	for i: int in BULLET_COUNT:
		var bullet: Bullet = (load(BULLET_SCENE) as PackedScene).instantiate()
		add_child(bullet)
		bullet.park()
		_bullets.append(bullet)
	for i: int in CASING_COUNT:
		var casing: Casing = (load(CASING_SCENE) as PackedScene).instantiate()
		add_child(casing)
		casing.park()
		_casings.append(casing)

	var hole_mesh := QuadMesh.new()
	hole_mesh.size = Vector2(0.012, 0.012)
	var hole_material := StandardMaterial3D.new()
	hole_material.albedo_color = Color(0.02, 0.02, 0.02)
	hole_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hole_mesh.material = hole_material
	for i: int in HOLE_COUNT:
		var hole := MeshInstance3D.new()
		hole.mesh = hole_mesh
		hole.visible = false
		add_child(hole)
		_holes.append(hole)


func fire_bullet(cartridge: CartridgeSpec, from: Vector3, velocity: Vector3) -> Bullet:
	var bullet := _bullets[_next_bullet]
	_next_bullet = (_next_bullet + 1) % BULLET_COUNT
	bullet.launch(cartridge, from, velocity)
	bullet_fired.emit()
	return bullet


func eject_casing(
	cartridge: CartridgeSpec, from: Vector3, orientation: Basis, velocity: Vector3, spin: Vector3, live: bool
) -> Casing:
	var casing := _casings[_next_casing]
	_next_casing = (_next_casing + 1) % CASING_COUNT
	casing.launch(cartridge, from, orientation, velocity, spin, live)
	return casing


## A bullet that only grazed something flies on, so it isn't stopped here.
func on_bullet_hit(
	bullet: Bullet, position: Vector3, normal: Vector3, collider: Object, energy: float, stopped := true
) -> void:
	if stopped:
		bullet.park()
	Sounds.pool.impact_on(collider, position, energy, sqrt(2.0 * maxf(energy, 0.0) / bullet.mass), bullet.mass, Sounds.Surface.METAL)
	bullet_hit.emit(collider, energy)
	# Moving targets would leave the hole floating, so only the static world keeps them.
	if collider is StaticBody3D and normal.length_squared() > 0.5:
		var hole := _holes[_next_hole]
		_next_hole = (_next_hole + 1) % HOLE_COUNT
		var up := Vector3.UP if absf(normal.y) < 0.95 else Vector3.RIGHT
		hole.global_transform = Transform3D(Basis.looking_at(-normal, up), position + normal * 0.002)
		hole.visible = true


## A small steel part snapping home inside something: a latch, a detent, a hammer on an empty chamber. The energy is
## what gets out as sound, which is a few percent of what the part had, and it rings the whole thing it's part of. The
## defaults are a magazine catch, about 10 g let go by its spring at 2 m/s.
func play_click(position: Vector3, energy := 0.02, part_mass := 0.01, body_mass := 1.0) -> void:
	Sounds.pool.impact(position, Sounds.Surface.GUN, energy, sqrt(2.0 * energy / part_mass), body_mass, Sounds.Surface.GUN, part_mass)


## Removes bullets, casings and holes left over from before a scene reload, and lets the new scene settle quietly.
func clear() -> void:
	Sounds.pool.hush()
	for bullet: Bullet in _bullets:
		bullet.park()
	for casing: Casing in _casings:
		casing.park()
	for hole: MeshInstance3D in _holes:
		hole.visible = false
