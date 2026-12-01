extends GutTest
## The range's moving targets: each is steel on a hinge that only a bullet's momentum moves.

const NINE: CartridgeSpec = preload("res://weapons/parts/cartridge_9x19.tres")
const RIFLE: CartridgeSpec = preload("res://weapons/parts/cartridge_556x45.tres")


func before_each() -> void:
	Ballistics.pool.clear()


func _place(path: String, at: Vector3) -> Node3D:
	var node: Node3D = (load(path) as PackedScene).instantiate()
	node.position = at
	add_child_autofree(node)
	return node


## From 3 m in front, straight at a point.
func _shoot(cartridge: CartridgeSpec, at: Vector3, speed: float) -> void:
	Ballistics.pool.fire_bullet(cartridge, at + Vector3(0, 0, 3), Vector3(0, 0, -speed))


func test_a_hit_is_counted_and_lights_up_only_the_plate_it_hit() -> void:
	var near: Target = _place("res://sandbox/steel_target.tscn", Vector3(0, 300, 0)).get_node("Plate")
	var other: Target = _place("res://sandbox/steel_target.tscn", Vector3(2, 300, 0)).get_node("Plate")
	watch_signals(near)
	await wait_physics_frames(10)
	_shoot(NINE, near.global_position, 360.0)
	await wait_physics_frames(4)
	assert_eq(near.hits, 1)
	assert_eq(other.hits, 0)
	assert_signal_emitted(near, "hit")
	assert_almost_eq(near.last_energy, 0.5 * NINE.bullet_mass * 360.0 * 360.0, 60.0, "what the bullet arrived with")
	var lit: StandardMaterial3D = near.flash_mesh.get_active_material(0)
	var dark: StandardMaterial3D = other.flash_mesh.get_active_material(0)
	assert_gt(lit.emission_energy_multiplier, 0.5, "lit")
	assert_eq(dark.emission_energy_multiplier, 0.0, "the one beside it isn't")
	await wait_seconds(near.flash_time + 0.2)
	assert_eq(lit.emission_energy_multiplier, 0.0, "and it fades")


func test_a_rack_plate_stands_until_hit_then_falls_and_the_rack_resets() -> void:
	var rack := _place("res://sandbox/plate_rack.tscn", Vector3(0, 310, 0))
	var plate: RigidBody3D = rack.get_node("Plate3")
	var beside: RigidBody3D = rack.get_node("Plate4")
	await wait_physics_frames(90)
	assert_gt(plate.global_basis.y.y, 0.98, "leaning on its stop")
	assert_gt(plate.global_basis.y.z, 0.0, "toward the shooter")
	_shoot(NINE, plate.global_position + Vector3(0, 0.1, 0), 360.0)
	await wait_physics_frames(60)
	assert_true(rack.is_down(plate), "knocked over backward")
	assert_lt(plate.global_basis.y.z, -0.9)
	assert_false(rack.is_down(beside), "the next one is still up")
	await wait_seconds(rack.reset_delay + rack.reset_time + 0.5)
	assert_false(rack.is_down(plate), "stood back up")
	await wait_seconds(1.0)
	assert_gt(plate.global_basis.y.y, 0.98, "and stays up with the motor off")
	assert_lt(plate.angular_velocity.length(), 0.2)


## Returns the lowest the top of the paddle got in the two seconds after a hit on its lower plate: 1 is upright, 0 level
## and -1 upside down.
func _spin(cartridge: CartridgeSpec, speed: float, at: Vector3) -> float:
	var paddle: Target = _place("res://sandbox/spinner.tscn", at).get_node("Paddle")
	await wait_physics_frames(30)
	assert_gt(paddle.global_basis.y.y, 0.999, "hangs upright")
	_shoot(cartridge, paddle.global_position + Vector3(0, -0.22, 0), speed)
	var lowest := 1.0
	for i: int in 180:
		await wait_physics_frames(1)
		lowest = minf(lowest, paddle.global_basis.y.y)
	assert_eq(paddle.hits, 1)
	return lowest


func test_a_pistol_swings_the_spinner_and_a_rifle_takes_it_over_the_top() -> void:
	var pistol := await _spin(NINE, 360.0, Vector3(0, 320, 0))
	assert_between(pistol, -0.7, 0.5, "a good swing, not a turn")
	var rifle := await _spin(RIFLE, 900.0, Vector3(3, 320, 0))
	assert_lt(rifle, -0.95, "all the way round")


func test_the_swinger_keeps_swinging_and_comes_back_from_a_hit() -> void:
	var plate: Target = _place("res://sandbox/swinger.tscn", Vector3(0, 330, 0)).get_node("Plate")
	var reach := func() -> float:
		var far := 0.0
		for i: int in 200:
			await wait_physics_frames(1)
			far = maxf(far, absf(plate.global_basis.y.x))
		return far
	assert_almost_eq(await reach.call(), sin(deg_to_rad(35.0)), 0.06, "35 degrees each way")
	await wait_seconds(8.0)
	assert_almost_eq(await reach.call(), sin(deg_to_rad(35.0)), 0.06, "still, some swings later")
	_shoot(RIFLE, plate.to_global(plate.center_of_mass), 900.0)
	await wait_seconds(0.3)
	assert_eq(plate.hits, 1, "it can be hit on the move")
	await wait_seconds(10.0)
	assert_almost_eq(await reach.call(), sin(deg_to_rad(35.0)), 0.08, "the drive brings the swing back")


func test_a_hand_pushes_a_hanging_plate() -> void:
	var plate: Target = _place("res://sandbox/steel_target.tscn", Vector3(0, 340, 0)).get_node("Plate")
	var hand: PhysicsHand = (load("res://player/physics_hand.tscn") as PackedScene).instantiate()
	add_child_autofree(hand)
	var grip := Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0))
	var at := plate.global_position + Vector3(0, -0.05, 0.3)
	hand.set_target(Transform3D(grip, at))
	await wait_physics_frames(10)
	for i: int in 40:
		at.z -= 0.012
		hand.set_target(Transform3D(grip, at))
		await wait_physics_frames(1)
	assert_lt(plate.global_basis.y.y, 0.995, "swung back on its hinge")
	assert_eq(plate.hits, 0, "and that's not a hit")

