extends SceneTree
## Bakes the shooting course's walls and floors into the voxels that the PC renderer traces bounced light through, and
## saves them next to the scene. Run it again after moving or adding a block in the building. It needs a window and
## the Forward+ renderer, which is what Windows runs:
## godot --xr-mode off --path . -s res://tools/bake_course_light.gd

const DATA_PATH := "res://sandbox/block_course_light.res"


func _initialize() -> void:
	print("Renderer: ", RenderingServer.get_current_rendering_method())
	var course: Node3D = (load("res://sandbox/block_course.tscn") as PackedScene).instantiate()
	root.add_child(course)
	# The blocks build their meshes as they come in.
	await process_frame
	await process_frame
	var light: VoxelGI = course.get_node("BouncedLight")
	var started := Time.get_ticks_msec()
	light.bake(course)
	print("Baked in ", Time.get_ticks_msec() - started, " ms")
	var data := light.data
	data.interior = true
	var saved := ResourceSaver.save(data, DATA_PATH, ResourceSaver.FLAG_COMPRESS)
	print("Saved " if saved == OK else "Could not save ", DATA_PATH)
	quit()
