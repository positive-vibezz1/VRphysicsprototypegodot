extends Node3D
## A timed run through the block course: walk through the start gate, put down everything on the way up through the
## building and get to the finish on its top floor. Dummies have to go down, and steel only has to be hit. Each target left standing
## adds a penalty to the time, so running past them isn't the fast way. The time is world time, as in the time trial,
## so bullet time is worth using. It finds its targets among its own children, so adding one to the scene adds it to
## the run.

## What's left in the building with every lamp out: next to nothing.
const DARK := Color(0.03, 0.03, 0.04)

## Seconds added for each target left standing at the finish.
@export var miss_penalty := 3.0
## Light that has already bounced off the walls, with every lamp lit, for when it isn't being traced: it comes from
## all sides alike, and goes down with each lamp shot out. The plaster sends back about half of what lands on it. On
## the PC renderer, with the head inside, the VoxelGI traces the bounces from where each lamp really is instead.
@export var fake_bounce := Color(0.2, 0.165, 0.125)
## Where the best run is kept.
@export var best_path := "user://shoot_course.cfg"

var running := false
## Of the run in progress, or the last one.
var time := 0.0
var shots := 0
var down := 0
var total := 0
var score := 0.0
var best := 0.0

var _dummies: Array[Dummy] = []
var _lamps: Array[HangingLamp] = []
var _done: Dictionary[Node, bool] = {}
var _shown := -1.0

@onready var _start: TrialGate = $Start
@onready var _finish: TrialGate = $Finish
@onready var _board: Label3D = $Sign
@onready var _finish_board: Label3D = $FinishBoard
@onready var _indoors: ReflectionProbe = $Indoors
@onready var _voxels: VoxelGI = $BouncedLight
## The inside of the building, in the course's space: the voxels reach 0.4 m past it all round.
@onready var _inside := AABB(_voxels.position - _voxels.size * 0.5, _voxels.size).grow(-0.4)
## Whether this renderer traces bounced light through the VoxelGI.
@onready var _traced := RenderingServer.get_current_rendering_method() == "forward_plus"


func _ready() -> void:
	for node: Node in find_children("*", "Node3D", true, false):
		if node is Dummy:
			_dummies.append(node)
			(node as Dummy).downed.connect(_on_target_done.bind(node))
			total += 1
		elif node is HangingLamp:
			_lamps.append(node)
			(node as HangingLamp).lit_changed.connect(_show_bounce)
		elif node is Target:
			(node as Target).hit.connect(_on_target_hit.bind(node))
			total += 1
	Ballistics.pool.bullet_fired.connect(_on_bullet_fired)
	_start.body_entered.connect(_on_start_entered)
	_finish.body_entered.connect(_on_finish_entered)
	var config := ConfigFile.new()
	config.load(best_path)
	best = config.get_value("best", "score", 0.0)
	_voxels.visible = false
	_show_bounce()
	_start.set_state(TrialGate.State.NEXT)
	_show("BLOCK COURSE\nwalk through START, drop every target, reach FINISH\n%d targets, +%.0f s for each one left%s" % [total, miss_penalty, _best_line()])


func _physics_process(delta: float) -> void:
	_trace_if_inside()
	if not running:
		return
	time += delta
	# Ten times a second is plenty for a clock, and keeps a string from being built every tick.
	if time - _shown >= 0.1:
		_shown = time
		_show("%.1f s   %d / %d down" % [time, down, total])


func _on_start_entered(_body: Node3D) -> void:
	running = true
	time = 0.0
	shots = 0
	down = 0
	_shown = -1.0
	_done.clear()
	for dummy: Dummy in _dummies:
		dummy.recovers = false
		dummy.reset()
	for lamp: HangingLamp in _lamps:
		lamp.relight()
	_start.set_state(TrialGate.State.PASSED)
	_finish.set_state(TrialGate.State.NEXT)
	DebugLog.event("trial", "block course run started, %d targets" % total)


func _on_finish_entered(_body: Node3D) -> void:
	if not running:
		return
	running = false
	score = time + miss_penalty * (total - down)
	var record := best == 0.0 or score < best
	if record:
		best = score
		var config := ConfigFile.new()
		config.set_value("best", "score", best)
		config.save(best_path)
	_show("%.1f s + %d left x %.0f s = %.1f s%s\n%d of %d down with %d shots%s" % [
		time, total - down, miss_penalty, score, "  NEW BEST" if record else "", down, total, shots, _best_line()
	])
	DebugLog.event("trial", "block course run: %.2f s, %d of %d down, %d shots, score %.2f, best %.2f" % [time, down, total, shots, score, best])
	for dummy: Dummy in _dummies:
		dummy.recovers = true
		dummy.reset()
	_start.set_state(TrialGate.State.NEXT)
	_finish.set_state(TrialGate.State.WAITING)


func _on_target_hit(_energy: float, target: Node) -> void:
	_on_target_done(target)


## Each target counts once a run.
func _on_target_done(target: Node) -> void:
	if running and not _done.has(target):
		_done[target] = true
		down += 1


func _on_bullet_fired() -> void:
	if running:
		shots += 1


## Seen from outside, Godot's VoxelGI in a headset paints ghost images of the gun and the building over walls, so it
## only runs with the head inside, where it looks right. Out of sight of it the fake bounce lights the doorways.
func _trace_if_inside() -> void:
	var camera := get_viewport().get_camera_3d()
	var wanted := _traced and camera != null and _inside.has_point(to_local(camera.global_position))
	if wanted != _voxels.visible:
		_voxels.visible = wanted
		_show_bounce()


func _show_bounce() -> void:
	var lit := 0
	for lamp: HangingLamp in _lamps:
		lit += int(not lamp.broken)
	_indoors.ambient_color = DARK if _voxels.visible else DARK + fake_bounce * (float(lit) / maxi(_lamps.size(), 1))


func _best_line() -> String:
	return "\nbest %.1f s" % best if best > 0.0 else ""


func _show(text: String) -> void:
	_board.text = text
	_finish_board.text = text
