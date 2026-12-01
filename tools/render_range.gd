extends SceneTree
## Renders the test range to PNGs, to check how it looks and reads without a headset.
## Run with a window (not --headless): godot --xr-mode off --resolution 1600x1000 --path . -s res://tools/render_range.gd -- <absolute out dir>

## Name, where the camera is, what it looks at, and its field of view.
const VIEWS: Array[Array] = [
	["range_from_table", Vector3(0, 1.6, 0.3), Vector3(0, 1.0, -15), 75.0],
	["range_left", Vector3(0, 1.6, -1.5), Vector3(-6, 1.0, -16), 50.0],
	["range_right", Vector3(0, 1.6, -1.5), Vector3(5, 1.0, -14), 50.0],
	["range_overview", Vector3(0, 14, 8), Vector3(0, 0, -14), 60.0],
	["course_outside", Vector3(8, 5, 6), Vector3(18, 4, -12), 70.0],
	["course_ground_floor", Vector3(18, 1.6, -4.5), Vector3(16, 1.2, -9), 80.0],
	["course_second_floor", Vector3(18, 5.1, -24.5), Vector3(18, 4.6, -10), 80.0],
	["course_top_floor", Vector3(18, 8.6, -5), Vector3(18, 7.6, -22), 80.0],
]
## Long enough for everything to settle onto its tables and stops.
const SETTLE_FRAMES := 90


func _initialize() -> void:
	var user_args := OS.get_cmdline_user_args()
	var out_dir := user_args[0] if user_args.size() > 0 else "user://"
	var range_scene: Node = (load("res://sandbox/range.tscn") as PackedScene).instantiate()
	root.add_child(range_scene)
	var camera := Camera3D.new()
	camera.near = 0.05
	camera.far = 400.0
	root.add_child(camera)
	for i: int in SETTLE_FRAMES:
		await process_frame
	camera.make_current()
	for view: Array in VIEWS:
		camera.fov = view[3]
		camera.look_at_from_position(view[1], view[2])
		await process_frame
		await RenderingServer.frame_post_draw
		var path := out_dir.path_join(view[0] + ".png")
		root.get_texture().get_image().save_png(path)
		print("Saved ", path)
	quit()
