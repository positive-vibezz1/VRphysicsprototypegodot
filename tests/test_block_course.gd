extends GutTest
## The block course in the range: its dummies stand where they were put, each can be shot from the route, and the
## player can walk and jump the whole route. The last wall is a climb, which test_player covers.

const NINE: CartridgeSpec = preload("res://weapons/parts/cartridge_9x19.tres")
const DUMMY_COUNT := 7
## Where each dummy is shot from on the route, at eye height, in the course's space.
const FIRING_POINTS: Dictionary[String, Vector3] = {
	"Dummy1": Vector3(1.2, 1.6, 1.0),
	"Dummy2": Vector3(-1.2, 1.6, -5.0),
	"Dummy3": Vector3(0.0, 3.1, -16.0),
	"Dummy4": Vector3(0.0, 3.1, -19.0),
	"Dummy5": Vector3(0.0, 2.8, -25.5),
	"Dummy6": Vector3(2.5, 1.6, -32.5),
	"Dummy7": Vector3(7.5, 3.6, -32.0),
}

## The same for the steel, with the shape to hit.
const STEEL_POINTS: Dictionary[String, Vector3] = {
	"SteelA/Plate": Vector3(1.2, 1.6, -2.0),
	"Swinger/Plate": Vector3(0.0, 1.6, -11.5),
	"PlateRack/Plate1": Vector3(0.0, 3.1, -17.5),
	"PlateRack/Plate5": Vector3(0.0, 3.1, -17.5),
	"SteelB/Plate": Vector3(0.0, 2.8, -24.0),
	"SteelC/Plate": Vector3(0.0, 1.6, -31.5),
}
const RIFLE: CartridgeSpec = preload("res://weapons/parts/cartridge_556x45.tres")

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
	_player.global_position = _course.to_global(Vector3(1.2, 0, 1))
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


## Steers the left stick at a spot on the course's floor plan until the player is there.
func _walk_to(x: float, z: float) -> void:
	var target := _course.to_global(Vector3(x, 0, z))
	for i: int in 400:
		var to := target - _player.global_position
		to.y = 0.0
		if to.length() < 0.3:
			return
		var direction := to.normalized()
		_left.set_input(&"primary", Vector2(direction.x, -direction.z))
		await get_tree().physics_frame
	fail_test("never got to %s, stuck at %s" % [Vector2(x, z), _course.to_local(_player.global_position)])


func test_every_dummy_stands_where_it_was_put() -> void:
	await wait_physics_frames(90)
	var dummies := 0
	for child: Node in _course.get_children():
		if child is Dummy:
			dummies += 1
			var stand: RigidBody3D = child.get_node("Stand")
			var body: RigidBody3D = child.get_node("Body")
			assert_almost_eq(stand.global_position.y, (child as Dummy).global_position.y + 0.14, 0.02, child.name + " on its block")
			assert_gt(body.global_basis.y.y, 0.99, child.name + " upright")
	assert_eq(dummies, DUMMY_COUNT)
	assert_eq(FIRING_POINTS.size(), DUMMY_COUNT, "and each has somewhere to be shot from")


func test_every_dummy_can_be_shot_from_the_route() -> void:
	await wait_physics_frames(30)
	for dummy_name: String in FIRING_POINTS:
		var dummy: Dummy = _course.get_node(dummy_name)
		var from := _course.to_global(FIRING_POINTS[dummy_name])
		var chest: Vector3 = (dummy.get_node("Body") as RigidBody3D).global_position + Vector3.UP * 0.25
		Ballistics.pool.fire_bullet(NINE, from, from.direction_to(chest) * 370.0)
		await wait_physics_frames(8)
		assert_lt(dummy.health, dummy.max_health, dummy_name + " hit")


func test_course_is_clear_of_the_steel_lanes() -> void:
	for child: Node in _course.get_children():
		if child is Node3D and child.name != "ClimbLip":
			assert_gt((child as Node3D).global_position.x, 7.0, child.name)


func test_the_route_can_be_walked_and_jumped_to_the_last_wall() -> void:
	await _walk_to(1.2, -4.5)
	await _walk_to(-1.2, -5.0)
	await _walk_to(-1.2, -8.0)
	await _walk_to(0.0, -11.5)
	await _walk_to(0.0, -16.5)
	assert_almost_eq(_player.global_position.y, 1.5, 0.15, "walked up the ramp onto the deck")

	# Walk off the far edge of the deck with a jump, at walking speed.
	_left.set_input(&"primary", Vector2(0, 1))
	while _course.to_local(_player.global_position).z > -20.2:
		await get_tree().physics_frame
	_right.set_input(&"jump", true)
	await wait_physics_frames(2)
	_right.set_input(&"jump", false)
	await wait_physics_frames(30)
	while _course.to_local(_player.global_position).z > -24.0:
		await get_tree().physics_frame
	assert_almost_eq(_player.global_position.y, 1.2, 0.15, "cleared the gap")

	await _walk_to(0.0, -32.0)
	assert_almost_eq(_player.global_position.y, 0.0, 0.1, "dropped into the alley")
	await _walk_to(3.5, -32.5)
	await _walk_to(6.4, -32.5)
	_left.set_input(&"primary", Vector2.ZERO)
	assert_almost_eq(_player.global_position.y, 0.0, 0.1, "at the foot of the last wall")


func test_the_last_wall_has_a_lip_a_hand_can_reach() -> void:
	var lip: StaticBody3D = _course.get_node("ClimbLip")
	assert_ne(lip.collision_layer & PhysicsHand.CLIMBABLE_LAYER, 0, "can be gripped")
	assert_between(lip.global_position.y, 1.8, 2.3, "and reached from the floor")


func test_the_steel_can_be_seen_from_the_route() -> void:
	await wait_physics_frames(30)
	var space := _course.get_world_3d().direct_space_state
	for path: String in STEEL_POINTS:
		var plate: RigidBody3D = _course.get_node(path)
		var shape: Node3D = plate.get_node("CollisionShape3D")
		var seen := space.intersect_ray(PhysicsRayQueryParameters3D.create(_course.to_global(STEEL_POINTS[path]), shape.global_position, 1 | 512))
		assert_eq(seen.get("collider"), plate, path + " is in view")
	assert_eq(_course.total, DUMMY_COUNT + 9, "7 dummies, 3 plates, a swinger and a rack of 5")


## Puts the body in the finish gate, as climbing the last wall would. test_player covers the climb.
func _finish() -> void:
	_left.set_input(&"primary", Vector2.ZERO)
	_player.linear_velocity = Vector3.ZERO
	_player.global_position = _course.to_global(Vector3(9.6, 2.05, -32))
	await wait_physics_frames(5)


func test_a_run_times_the_route_and_counts_what_went_down() -> void:
	assert_false(_course.running, "not until the gate")
	await _walk_to(1.2, -2.5)
	_left.set_input(&"primary", Vector2.ZERO)
	assert_true(_course.running, "walking through the start gate starts it")
	var dummy: Dummy = _course.get_node("Dummy1")
	var head: RigidBody3D = dummy.get_node("Head")
	var plate: RigidBody3D = _course.get_node("SteelA/Plate")
	var from := _player.global_position + Vector3.UP * 1.6
	Ballistics.pool.fire_bullet(RIFLE, from, from.direction_to(head.global_position) * 900.0)
	Ballistics.pool.fire_bullet(NINE, from, from.direction_to(plate.global_position) * 370.0)
	Ballistics.pool.fire_bullet(NINE, from, from.direction_to(plate.global_position) * 370.0)
	await wait_seconds(dummy.recovery_time + 1.0)
	assert_eq(dummy.health, 0.0, "what's down stays down for the run")
	assert_eq(_course.down, 2, "a dummy and a plate, the plate once")
	assert_eq(_course.shots, 3)
	await _finish()
	assert_false(_course.running)
	assert_almost_eq(_course.score, _course.time + _course.miss_penalty * (_course.total - 2), 0.001, "time plus what was left")
	assert_gt(_course.time, dummy.recovery_time)
	assert_eq(_course.best, _course.score, "a first run is the best")
	assert_eq(dummy.health, dummy.max_health, "and everything gets back up")
	assert_string_contains((_course.get_node("Sign") as Label3D).text, "NEW BEST")
	var saved := ConfigFile.new()
	saved.load(_course.best_path)
	assert_almost_eq(saved.get_value("best", "score", 0.0) as float, _course.score as float, 0.001)


func test_the_finish_does_nothing_without_a_run() -> void:
	await _finish()
	assert_eq(_course.score, 0.0)
	assert_eq(_course.best, 0.0)

