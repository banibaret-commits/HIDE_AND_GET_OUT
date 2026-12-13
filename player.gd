#
#extends CharacterBody3D
#
## Movement settings
#@export var speed: float = 5.0
#@export var jump_velocity: float = 4.5
#@export var mouse_sensitivity: float = 0.002
#
## Gravity
#var gravity: float = 9.8
#var controls_enabled: bool = true
#
#@onready var camera: Camera3D = $SpringArm3D/Camera3D
#
#
#func _ready() -> void:
	#_add_key_action("move_forward", KEY_W)
	#_add_key_action("move_forward", KEY_UP)
	#_add_key_action("move_back", KEY_S)
	#_add_key_action("move_back", KEY_DOWN)
	#_add_key_action("move_left", KEY_A)
	#_add_key_action("move_left", KEY_LEFT)
	#_add_key_action("move_right", KEY_D)
	#_add_key_action("move_right", KEY_RIGHT)
	#_add_key_action("interact", KEY_E)
	#Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
#
#
#func _unhandled_input(event: InputEvent) -> void:
	#if event is InputEventMouseMotion:
		#if not controls_enabled or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			#return
		#rotate_y(-event.relative.x * mouse_sensitivity)
		#camera.rotate_x(-event.relative.y * mouse_sensitivity)
		#camera.rotation.x = clampf(
			#camera.rotation.x,
			#deg_to_rad(-80),
			#deg_to_rad(80)
		#)
#
	#if event.is_action_pressed("ui_cancel"):
		#Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
#
	#if controls_enabled and event is InputEventMouseButton and event.pressed:
		#Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
#
#
#func _physics_process(delta: float) -> void:
	#if not is_on_floor():
		#velocity.y -= gravity * delta
#
	#if controls_enabled and Input.is_action_just_pressed("ui_accept") and is_on_floor():
		#velocity.y = jump_velocity
#
	#var input_dir := Vector2.ZERO
	#if controls_enabled:
		#input_dir = Input.get_vector(
			#"move_left",
			#"move_right",
			#"move_forward",
			#"move_back"
		#)
#
	#var direction := (transform.basis * Vector3(
		#input_dir.x, 0, input_dir.y
	#)).normalized()
#
	#if direction:
		#velocity.x = direction.x * speed
		#velocity.z = direction.z * speed
	#else:
		#velocity.x = move_toward(velocity.x, 0, speed)
		#velocity.z = move_toward(velocity.z, 0, speed)
#
	#move_and_slide()
#
#
#func set_controls_enabled(enabled: bool) -> void:
	#controls_enabled = enabled
	#if not enabled:
		#velocity.x = 0.0
		#velocity.z = 0.0
#
#
#func _add_key_action(action_name: String, key: Key) -> void:
	#if not InputMap.has_action(action_name):
		#InputMap.add_action(action_name)
#
	#var event := InputEventKey.new()
	#event.physical_keycode = key
	#if not InputMap.action_has_event(action_name, event):
		#InputMap.action_add_event(action_name, event)



extends CharacterBody3D

@export var speed: float = 4.0
@export var mouse_sensitivity: float = 0.002

@onready var head: Node3D = $Head

const JUMP_VELOCITY = 4.5
var gravity = ProjectSettings.get_setting("physics/3d/default_gravity")
var controls_enabled := true

func _ready():
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _unhandled_input(event):
	if event is InputEventMouseMotion:
		if not controls_enabled or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			return
		rotate_y(-event.relative.x * mouse_sensitivity)
		head.rotate_x(-event.relative.y * mouse_sensitivity)
		head.rotation.x = clamp(
			head.rotation.x,
			deg_to_rad(-85),
			deg_to_rad(85)
		)

	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	if controls_enabled and event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _physics_process(delta):
	if not is_on_floor():
		velocity.y -= gravity * delta

	if controls_enabled and Input.is_action_just_pressed("ui_accept") and is_on_floor():
		velocity.y = JUMP_VELOCITY

	var input_dir := Vector2.ZERO
	if controls_enabled:
		input_dir = Input.get_vector(
			"ui_left",
			"ui_right",
			"ui_up",
			"ui_down"
		)

	var direction = (transform.basis *
		Vector3(input_dir.x, 0, input_dir.y)).normalized()

	if direction:
		velocity.x = direction.x * speed
		velocity.z = direction.z * speed
	else:
		velocity.x = move_toward(velocity.x, 0, speed)
		velocity.z = move_toward(velocity.z, 0, speed)

	move_and_slide()


func set_controls_enabled(enabled: bool) -> void:
	controls_enabled = enabled
	if not enabled:
		velocity.x = 0.0
		velocity.z = 0.0
