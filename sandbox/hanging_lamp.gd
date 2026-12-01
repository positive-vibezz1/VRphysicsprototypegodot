class_name HangingLamp
extends RigidBody3D
## A lamp on a cord, pinned to whatever is above it. It's a body like any other, so a hand, a gun or a bullet sets it
## swinging and the light and the shadows swing with it. A bullet also breaks the bulb, and the room goes dark until
## the lamp is lit again.

## From the pin down to the shade, in m.
@export var cord_length := 0.7

## The bulb broke or was lit again.
signal lit_changed

var broken := false

@onready var _light: OmniLight3D = $Light
@onready var _bulb: MeshInstance3D = $Bulb


func _ready() -> void:
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3.DOWN * cord_length
	for part: Node3D in [$CollisionShape3D as Node3D, $Shade as Node3D, _bulb, _light]:
		part.position.y -= cord_length
	var cord: MeshInstance3D = $Cord
	cord.position.y = -0.5 * cord_length
	cord.scale.y = cord_length
	var pin := PinJoint3D.new()
	add_child(pin)
	pin.node_a = pin.get_path_to(self)
	Ballistics.pool.bullet_hit.connect(_on_bullet_hit)


func relight() -> void:
	broken = false
	_light.visible = true
	_bulb.visible = true
	lit_changed.emit()


func _on_bullet_hit(collider: Object, _energy: float) -> void:
	if collider == self and not broken:
		broken = true
		_light.visible = false
		_bulb.visible = false
		lit_changed.emit()
		DebugLog.event("hit", "%s shot out" % name)
