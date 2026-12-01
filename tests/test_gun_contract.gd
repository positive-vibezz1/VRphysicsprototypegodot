extends GutTest
## Every gun scene under res://weapons, found by looking, so a new gun is held to the same checks without adding a test:
## it has the parts Gun and the hands look for, takes the magazine it names, fires, cycles and locks back when empty.

const HAND_SCENE: PackedScene = preload("res://player/physics_hand.tscn")
const LEVEL_GRIP := Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0))

var _shots := 0


func before_each() -> void:
	_shots = 0
	Ballistics.pool.clear()


## Scenes whose root is a Gun.
func _gun_scenes(folder := "res://weapons") -> Array[String]:
	var found: Array[String] = []
	for sub: String in DirAccess.get_directories_at(folder):
		found.append_array(_gun_scenes(folder.path_join(sub)))
	for file: String in DirAccess.get_files_at(folder):
		if file.ends_with(".tscn"):
			var path := folder.path_join(file)
			var root := (load(path) as PackedScene).instantiate()
			if root is Gun:
				found.append(path)
			root.free()
	return found


func test_there_are_guns_to_check() -> void:
	assert_gt(_gun_scenes().size(), 1)


func test_every_gun_has_its_parts_and_its_own_magazine() -> void:
	for path: String in _gun_scenes():
		var gun: Gun = (load(path) as PackedScene).instantiate()
		add_child_autofree(gun)
		assert_not_null(gun.cartridge, path + " has a cartridge")
		for part: String in ["Frame", "Bolt", "Rail", "FireControl", "Frame/MagWell", "Frame/Muzzle", "Frame/Muzzle/Flash",
				"Bolt/EjectionPort", "Frame/Grip"]:
			assert_true(gun.has_node(part), "%s has %s" % [path, part])
		assert_eq(gun.frame.collision_layer, 8, path + " frame is on the gun frame layer")
		assert_eq(gun.bolt.collision_layer, 16, path + " bolt is on the moving part layer")
		assert_not_null(gun.mag_well.magazine_scene, path + " names the magazine that fits it")
		var mag: Magazine = gun.mag_well.magazine_scene.instantiate()
		add_child_autofree(mag)
		assert_true(gun.mag_well.fits(mag), path + " takes that magazine")
		assert_eq(mag.cartridge, gun.cartridge, path + " and its magazine hold the same cartridge")
		assert_eq(mag.collision_layer, 32, path + " magazine is on the magazine layer")
		assert_true(mag.has_node("GrabPoint") and mag.has_node("TopRound"), path + " magazine can be held and shows its top round")
		if gun.start_magazine:
			assert_true(gun.mag_well.fits(gun.start_magazine), path + " starts with a magazine that fits")


func test_every_gun_fires_cycles_and_locks_back_on_empty() -> void:
	var at := Vector3(0, 400, 0)
	for path: String in _gun_scenes():
		at.x += 3.0
		_shots = 0
		var gun: Gun = (load(path) as PackedScene).instantiate()
		gun.position = at
		add_child_autofree(gun)
		gun.cartridge.dud_chance = 0.0
		gun.shot_fired.connect(func(_shot: GasSim.Shot, _energy: float) -> void: _shots += 1)
		var hand: PhysicsHand = HAND_SCENE.instantiate()
		add_child_autofree(hand)
		hand.set_target(Transform3D(LEVEL_GRIP, at))
		await wait_physics_frames(1)
		hand.input_grip = 1.0
		hand.grab(gun.grip)
		await wait_physics_frames(10)
		# One in the chamber and two in the magazine.
		gun.mag_well.magazine.count = 2
		for shot: int in 3:
			hand.input_trigger = 1.0
			await wait_physics_frames(3)
			hand.input_trigger = 0.0
			await wait_physics_frames(40)
			assert_eq(_shots, shot + 1, "%s fired shot %d" % [path, shot + 1])
		assert_eq(gun.mag_well.magazine.count, 0, path + " fed from its magazine")
		assert_eq(gun.chamber, Gun.Chamber.EMPTY, path + " threw out the last case")
		assert_true(gun.catch_engaged, path + " locked back on the empty magazine")
		hand.input_trigger = 1.0
		await wait_physics_frames(6)
		assert_eq(_shots, 3, path + " doesn't fire with nothing in it")
