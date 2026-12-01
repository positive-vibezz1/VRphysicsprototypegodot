extends GutTest
## The shooting course in the range: a three floor building, dark but for its hanging lamps. Its targets stand where
## they were put and each can be shot from the route, the player can walk, climb and jump the route, the lamps are
## bodies that can be shot out, and a run is timed with a penalty for what's left standing. The ladder and the vault
## are a climb and a mantle, which test_player covers.

const NINE: CartridgeSpec = preload("res://weapons/parts/cartridge_9x19.tres")
const RIFLE: CartridgeSpec = preload("res://weapons/parts/cartridge_556x45.tres")
const DUMMY_COUNT := 9
const TARGET_COUNT := 18
const SECOND_FLOOR := 3.5
const THIRD_FLOOR := 7.0
## Where each target is shot from on the route, at eye height, in the course's space. Dummies are hit in the chest,
## and steel by the name of its plate.
const FIRING_POINTS: Dictionary[String, Vector3] = {
	"Dummy1": Vector3(6.0, 1.6, -6.5),
	"Dummy2": Vector3(10.0, 1.6, -12.5),
	"SteelA/Plate": Vector3(10.0, 1.6, -13.0),
	"Dummy3": Vector3(1.7, 1.6, -18.5),
	"PlateRack/Plate1": Vector3(1.7, 1.6, -19.0),
	"PlateRack/Plate5": Vector3(1.7, 1.6, -19.0),
	"Dummy4": Vector3(5.0, 4.15, -28.7),
	"Dummy5": Vector3(6.0, 5.1, -23.0),
	"Dummy6": Vector3(6.0, 5.1, -19.0),
	"Swinger/Plate": Vector3(6.0, 5.1, -19.0),
	"SteelB/Plate": Vector3(6.0, 5.1, -13.0),
	"Dummy7": Vector3(3.0, 8.6, -7.0),
	"Dummy8": Vector3(6.0, 8.6, -14.0),
	"SteelC/Plate": Vector3(6.0, 8.6, -14.0),
	"Dummy9": Vector3(6.0, 8.6, -22.0),
}

var _left: XRControllerTracker
var _right: XRControllerTracker
var _player: Player
var _course: Node3D


func before_each() -> void:
	Ballistics.pool.clear()
	_left = _tracker(&"left_hand", Vector3(-0.2, 1.1, -0.2))
	_right = _tracker(&"right_hand", Vector3(0.2, 1.1, -0.2))
	var range_scene: Node3D = (load(ProjectSettings.get_setting("application/run/main_scene")) as PackedScene).instantiate()
	add_child_autofree(range_scene)
	_player = range_scene.get_node("Player")
	_course = range_scene.get_node("BlockCourse")
	_course.best_path = "user://test_shoot_course.cfg"
	DirAccess.remove_absolute(_course.best_path)
	_course.best = 0.0
	_player.global_position = _course.to_global(Vector3(6, 0, 0))
	await wait_physics_frames(10)


func after_each() -> void:
	XRServer.remove_tracker(_left)
	XRServer.remove_tracker(_right)


func _tracker(tracker_name: StringName, at: Vector3) -> XRControllerTracker:
	var tracker := XRControllerTracker.new()
	tracker.name = tracker_name
	tracker.type = XRServer.TRACKER_CONTROLLER
	XRServer.add_tracker(tracker)
	var pose := Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0)), at)
	tracker.set_pose(&"grip", pose, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	return tracker


func _here() -> Vector3:
	return _course.to_local(_player.global_position)


## Steers the left stick at a spot on the course's floor plan until the player is there.
func _walk_to(x: float, z: float) -> void:
	var target := _course.to_global(Vector3(x, 0, z))
	for i: int in 500:
		var to := target - _player.global_position
		to.y = 0.0
		if to.length() < 0.3:
			return
		var direction := to.normalized()
		_left.set_input(&"primary", Vector2(direction.x, -direction.z))
		await get_tree().physics_frame
	fail_test("never got to %s, stuck at %s" % [Vector2(x, z), _here()])


## Walks along z with the stick held, jumps on crossing a line, and carries on to another.
func _jump_across(stick_y: float, jump_at: float, land_past: float) -> void:
	_left.set_input(&"primary", Vector2(0, stick_y))
	var heading := -signf(stick_y)
	for i: int in 400:
		if (_here().z - jump_at) * heading >= 0.0:
			break
		await get_tree().physics_frame
	_right.set_input(&"jump", true)
	await wait_physics_frames(2)
	_right.set_input(&"jump", false)
	for i: int in 400:
		if (_here().z - land_past) * heading >= 0.0:
			break
		await get_tree().physics_frame
	await wait_physics_frames(20)


## Puts the body somewhere on the course, standing still. For getting past what test_player covers.
func _put(at: Vector3) -> void:
	_left.set_input(&"primary", Vector2.ZERO)
	_player.linear_velocity = Vector3.ZERO
	_player.global_position = _course.to_global(at)
	await wait_physics_frames(10)


## What a firing point's bullet has to reach: a dummy's chest or the middle of a plate.
func _aim_point(path: String) -> Vector3:
	var node := _course.get_node(path)
	if node is Dummy:
		return (node.get_node("Body") as RigidBody3D).global_position + Vector3.UP * 0.25
	return (node.get_node("CollisionShape3D") as Node3D).global_position


func test_every_dummy_stands_where_it_was_put() -> void:
	await wait_physics_frames(90)
	var dummies := 0
	for child: Node in _course.get_children():
		if child is Dummy:
			dummies += 1
			var stand: RigidBody3D = child.get_node("Stand")
			var body: RigidBody3D = child.get_node("Body")
			assert_almost_eq(stand.global_position.y, (child as Dummy).global_position.y + 0.14, 0.02, child.name + " on its floor")
			assert_gt(body.global_basis.y.y, 0.99, child.name + " upright")
	assert_eq(dummies, DUMMY_COUNT)
	assert_eq(_course.total, TARGET_COUNT, "9 dummies, 3 plates, a swinger and a rack of 5")


func test_every_target_can_be_seen_from_the_route() -> void:
	await wait_physics_frames(30)
	var space := _course.get_world_3d().direct_space_state
	for path: String in FIRING_POINTS:
		var from := _course.to_global(FIRING_POINTS[path])
		var seen := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, _aim_point(path), 1 | 512))
		var hit: Node = seen.get("collider")
		assert_true(hit != null and _course.get_node(path).is_ancestor_of(hit) or hit == _course.get_node(path), "%s is in view, not behind %s" % [path, hit])


func test_every_dummy_can_be_shot_from_the_route() -> void:
	await wait_physics_frames(30)
	for path: String in FIRING_POINTS:
		var dummy := _course.get_node(path) as Dummy
		if dummy:
			var from := _course.to_global(FIRING_POINTS[path])
			Ballistics.pool.fire_bullet(NINE, from, from.direction_to(_aim_point(path)) * 370.0)
			await wait_physics_frames(8)
			assert_lt(dummy.health, dummy.max_health, path + " hit")


func test_course_is_clear_of_the_steel_lanes() -> void:
	for child: Node in _course.get_children():
		if child is Node3D:
			assert_gt((child as Node3D).global_position.x, 7.0, child.name)


func test_the_ground_floor_winds_to_a_ramp_up_to_a_gap_to_jump() -> void:
	await _walk_to(6.0, -7.0)
	assert_true(_course.running, "walking in through the start gate starts a run")
	await _walk_to(10.2, -10.0)
	await _walk_to(10.2, -13.5)
	await _walk_to(1.7, -15.0)
	await _walk_to(1.7, -19.5)
	await _walk_to(10.2, -21.0)
	await _walk_to(10.2, -25.5)
	await _walk_to(11.0, -28.7)
	assert_almost_eq(_here().y, 0.0, 0.1, "still on the ground at the foot of the ramp")
	await _walk_to(1.5, -28.7)
	assert_almost_eq(_here().y, SECOND_FLOOR, 0.15, "walked up the ramp to the second floor")
	await _walk_to(4.0, -24.5)
	await _jump_across(-1.0, -22.3, -19.8)
	assert_almost_eq(_here().y, SECOND_FLOOR, 0.15, "cleared the gap in the floor")
	await _walk_to(4.0, -15.0)
	assert_lt(_here().z, -14.2, "and the wall across the floor has to be vaulted")


func test_missing_the_gap_drops_back_to_the_ground_floor() -> void:
	await _put(Vector3(4.0, SECOND_FLOOR + 0.05, -24.5))
	_left.set_input(&"primary", Vector2(0, -1))
	await wait_physics_frames(120)
	_left.set_input(&"primary", Vector2.ZERO)
	await wait_physics_frames(60)
	assert_almost_eq(_here().y, 0.0, 0.15, "down in the room below")


func test_the_vault_and_the_ladder_have_holds_within_reach() -> void:
	var lip: StaticBody3D = _course.get_node("VaultLip")
	assert_ne(lip.collision_layer & PhysicsHand.CLIMBABLE_LAYER, 0, "the vault's lip can be gripped")
	assert_between(lip.position.y - SECOND_FLOOR, 0.9, 1.3, "at chest height")
	var last := SECOND_FLOOR
	for i: int in 9:
		var rung: StaticBody3D = _course.get_node("Rung%d" % (i + 1))
		assert_ne(rung.collision_layer & PhysicsHand.CLIMBABLE_LAYER, 0)
		assert_lt(rung.position.y - last, 0.45, "rung %d is a reach from the one below" % (i + 1))
		last = rung.position.y
	# As on the time trial's ladder, which the mantle is tested against.
	assert_almost_eq(THIRD_FLOOR - last, 0.2, 0.01, "the top rung is just under the floor it leads to")


func test_the_top_floor_is_a_broken_catwalk_to_the_finish() -> void:
	await _walk_to(6.0, -7.0)
	await _put(Vector3(6.0, THIRD_FLOOR + 0.05, -10.0))
	await _walk_to(6.0, -16.0)
	await _jump_across(1.0, -17.3, -19.6)
	assert_almost_eq(_here().y, THIRD_FLOOR, 0.15, "cleared the break in the catwalk")
	await _walk_to(6.0, -28.0)
	assert_true(_course.running, "not over yet")
	await _walk_to(6.0, -31.6)
	_left.set_input(&"primary", Vector2.ZERO)
	assert_almost_eq(_here().y, THIRD_FLOOR, 0.15, "out on the balcony")
	assert_false(_course.running, "through the finish")
	assert_almost_eq(_course.score as float, (_course.time + _course.miss_penalty * TARGET_COUNT) as float, 0.001, "nothing shot, so every target counts against it")


func test_stepping_off_the_catwalk_lands_on_the_floor_below() -> void:
	await _put(Vector3(6.0, THIRD_FLOOR + 0.05, -16.5))
	_left.set_input(&"primary", Vector2(1, 0))
	await wait_physics_frames(150)
	assert_almost_eq(_here().y, SECOND_FLOOR, 0.15)


func test_a_run_counts_what_went_down_and_keeps_it_down() -> void:
	await _walk_to(6.0, -7.0)
	_left.set_input(&"primary", Vector2.ZERO)
	assert_true(_course.running)
	var dummy: Dummy = _course.get_node("Dummy1")
	var head: RigidBody3D = dummy.get_node("Head")
	var from := _course.to_global(FIRING_POINTS["Dummy1"])
	Ballistics.pool.fire_bullet(RIFLE, from, from.direction_to(head.global_position) * 900.0)
	from = _course.to_global(FIRING_POINTS["SteelA/Plate"])
	Ballistics.pool.fire_bullet(NINE, from, from.direction_to(_aim_point("SteelA/Plate")) * 370.0)
	Ballistics.pool.fire_bullet(NINE, from, from.direction_to(_aim_point("SteelA/Plate")) * 370.0)
	await wait_seconds(dummy.recovery_time + 1.0)
	assert_eq(dummy.health, 0.0, "what's down stays down for the run")
	assert_eq(_course.down, 2, "a dummy and a plate, the plate once")
	assert_eq(_course.shots, 3)
	await _put(Vector3(6.0, THIRD_FLOOR + 0.05, -31.8))
	assert_false(_course.running)
	assert_almost_eq(_course.score as float, (_course.time + _course.miss_penalty * (TARGET_COUNT - 2)) as float, 0.001, "time plus what was left")
	assert_eq(_course.best, _course.score, "a first run is the best")
	assert_eq(dummy.health, dummy.max_health, "and everything gets back up")
	assert_string_contains((_course.get_node("Sign") as Label3D).text, "NEW BEST")
	var saved := ConfigFile.new()
	saved.load(_course.best_path)
	assert_almost_eq(saved.get_value("best", "score", 0.0) as float, _course.score as float, 0.001)


func test_the_finish_does_nothing_without_a_run() -> void:
	await _put(Vector3(6.0, THIRD_FLOOR + 0.05, -31.8))
	assert_eq(_course.score, 0.0)
	assert_eq(_course.best, 0.0)


func test_a_lamp_hangs_still_swings_when_shot_and_goes_out() -> void:
	var lamp: HangingLamp = _course.get_node("Lamp1")
	var light: OmniLight3D = lamp.get_node("Light")
	await wait_physics_frames(60)
	assert_lt(lamp.angular_velocity.length(), 0.05, "hangs still")
	assert_true(light.visible)
	assert_true(light.shadow_enabled, "and casts shadows")
	var shade := lamp.to_global(lamp.center_of_mass)
	var from := shade + Vector3(1.5, -1.0, 2.0)
	Ballistics.pool.fire_bullet(NINE, from, from.direction_to(shade) * 370.0)
	await wait_physics_frames(6)
	assert_true(lamp.broken, "shot out")
	assert_false(light.visible, "and dark")
	assert_gt(lamp.angular_velocity.length(), 0.3, "and swinging on its cord")
	assert_almost_eq(lamp.to_global(lamp.center_of_mass).distance_to(lamp.global_position), lamp.cord_length, 0.02, "still on it")
	await _walk_to(6.0, -7.0)
	assert_false(lamp.broken, "a new run lights it again")
	assert_true(light.visible)


func test_the_building_shuts_out_the_sky() -> void:
	var probe: ReflectionProbe = _course.get_node("Indoors")
	assert_true(probe.interior)
	assert_eq(probe.ambient_mode, ReflectionProbe.AMBIENT_COLOR)
	_course._traced = true
	await _put(Vector3(6.0, 0.05, -9.0))
	assert_lt(probe.ambient_color.get_luminance(), 0.1, "what light there is comes from the lamps")
	var space := _course.get_world_3d().direct_space_state
	# Straight up from each floor, something is overhead.
	for at: Vector3 in [Vector3(3, 1, -9), Vector3(9, 4.5, -25), Vector3(6, 8, -18)]:
		var up := _course.to_global(at)
		assert_false(space.intersect_ray(PhysicsRayQueryParameters3D.create(up, up + Vector3.UP * 20.0, 1)).is_empty(), "roofed over at %s" % at)


func test_where_light_isnt_traced_its_bounce_follows_the_lamps_still_lit() -> void:
	var probe: ReflectionProbe = _course.get_node("Indoors")
	_course._traced = false
	_course._show_bounce()
	var all_lit := probe.ambient_color.get_luminance()
	assert_gt(all_lit, _course.DARK.get_luminance() * 3.0, "the walls send some of it back")
	var lamp: HangingLamp = _course.get_node("Lamp1")
	var shade := lamp.to_global(lamp.center_of_mass)
	var from := shade + Vector3(1.5, -1.0, 2.0)
	Ballistics.pool.fire_bullet(NINE, from, from.direction_to(shade) * 370.0)
	await wait_physics_frames(6)
	assert_true(lamp.broken)
	assert_lt(probe.ambient_color.get_luminance(), all_lit, "less of it with a lamp out")
	lamp.relight()
	assert_almost_eq(probe.ambient_color.get_luminance(), all_lit, 0.0001, "and back when it's lit again")


func test_where_light_is_traced_the_voxels_cover_the_building_and_the_fake_stays_out_of_it() -> void:
	var voxels: VoxelGI = _course.get_node("BouncedLight")
	assert_not_null(voxels.data, "baked by tools/bake_course_light.gd")
	assert_true(voxels.data.interior, "the sky has no say in here")
	for corner: Vector3 in [Vector3(0, 0, -6), Vector3(12, 10.5, -30)]:
		assert_true(AABB(voxels.position - voxels.size * 0.5, voxels.size).has_point(corner), "covers %s" % corner)
	var probe: ReflectionProbe = _course.get_node("Indoors")
	_course._traced = true
	await _put(Vector3(6.0, 0.05, -9.0))
	assert_true(voxels.visible, "traced with the head inside")
	assert_eq(probe.ambient_color, _course.DARK, "and nothing faked on top")
	(_course.get_node("Lamp1") as HangingLamp).relight()
	assert_eq(probe.ambient_color, _course.DARK)
	await _put(Vector3(6.0, 0.05, 0.0))
	assert_false(voxels.visible, "off outside, where it ghosts in a headset")
	assert_gt(probe.ambient_color.get_luminance(), _course.DARK.get_luminance() * 3.0, "faked for what shows through the door")
