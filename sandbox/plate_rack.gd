extends Node3D
## A row of steel plates that fall over backward when hit. Each leans a little forward against its stop, so its own
## weight holds it up until a bullet tips it past upright. Some seconds after the first one falls, a motor on each
## hinge stands them all back up, as the reset bar on a real rack does, and then lets go.

## Seconds from the first plate falling to the reset.
@export var reset_delay := 5.0
## How long the motors run. A plate is up in about half of this.
@export var reset_time := 1.2

var _hinges: Array[HingeJoint3D] = []
var _plates: Array[RigidBody3D] = []
var _waiting := false


func _ready() -> void:
	for child: Node in get_children():
		if child is HingeJoint3D:
			_hinges.append(child)
			_plates.append(get_node(child.name.replace("Hinge", "Plate")))


func _physics_process(_delta: float) -> void:
	if _waiting:
		return
	for plate: RigidBody3D in _plates:
		if is_down(plate):
			_waiting = true
			get_tree().create_timer(reset_delay, false, true).timeout.connect(_reset)
			return


## Past 45 degrees it's on its way down or lying there.
static func is_down(plate: RigidBody3D) -> bool:
	return plate.global_basis.y.y < 0.7


func _reset() -> void:
	_run_motors(true)
	get_tree().create_timer(reset_time, false, true).timeout.connect(_run_motors.bind(false))


func _run_motors(on: bool) -> void:
	for i: int in _hinges.size():
		_hinges[i].set_flag(HingeJoint3D.FLAG_ENABLE_MOTOR, on)
		_plates[i].sleeping = false
	if not on:
		_waiting = false
