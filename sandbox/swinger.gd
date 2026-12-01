extends Target
## A plate on a long arm that keeps swinging, for a target that moves. A clockwork drive tops the swing up: a small
## torque the way it's already going, only while it swings lower than it should. It's a force like any other, so a hit
## still throws the swing off and the drive takes a few seconds to bring it back.

## How high the swing should reach, in rad from hanging straight down.
@export_range(0.0, 90.0, 1.0, "radians_as_degrees") var swing := deg_to_rad(35.0)
## Most the drive can turn the arm with, in N m. About a tenth of what the plate's weight does at full swing.
@export var drive_torque := 3.0
## From the hinge to the plate's center of mass, in m.
@export var arm_length := 1.2

@onready var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")


func _ready() -> void:
	super()
	can_sleep = false
	# Let go from the top of its swing.
	angular_velocity = global_basis.z * sqrt(2.0 * _gravity * (1.0 - cos(swing)) / arm_length)
	linear_velocity = angular_velocity.cross(global_basis * center_of_mass)


func _physics_process(_delta: float) -> void:
	var rate := angular_velocity.dot(global_basis.z)
	# Energy of the swing as the height it would reach: what it has, plus what its speed would still lift it.
	var height := arm_length * (1.0 - global_basis.y.y) + 0.5 * arm_length * arm_length * rate * rate / _gravity
	if height < arm_length * (1.0 - cos(swing)) and absf(rate) > 0.05:
		apply_torque(global_basis.z * signf(rate) * drive_torque)
