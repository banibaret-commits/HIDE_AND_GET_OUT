extends CharacterBody3D

signal interact_requested

@export var speed: float = 4.0
@export var jump_velocity: float = 4.5
@export var mouse_sensitivity: float = 0.002

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/SpringArm3D/Camera3D

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var controls_enabled := true
var pause_layer: CanvasLayer
var pause_panel: PanelContainer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_add_physical_key("move_forward", KEY_W)
	_add_physical_key("move_forward", KEY_UP)
	_add_physical_key("move_back", KEY_S)
	_add_physical_key("move_back", KEY_DOWN)
	_add_physical_key("move_left", KEY_A)
	_add_physical_key("move_left", KEY_LEFT)
	_add_physical_key("move_right", KEY_D)
	_add_physical_key("move_right", KEY_RIGHT)
	_add_physical_key("jump", KEY_SPACE)
	_add_physical_key("interact", KEY_E)
	_add_physical_key("look_behind", KEY_R)
	_build_pause_menu()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

const JUMP_VELOCITY = 4.5
var gravity = ProjectSettings.get_setting("physics/3d/default_gravity")
var controls_enabled = true

func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused:
		if event.is_action_pressed("ui_cancel"):
			_close_pause_menu()
			get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseMotion:
		if not controls_enabled:
		if not controls_enabled or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			return
		rotate_y(-event.relative.x * mouse_sensitivity)
		head.rotate_x(-event.relative.y * mouse_sensitivity)
		head.rotation.x = clampf(
			head.rotation.x,
			deg_to_rad(-80.0),
			deg_to_rad(80.0)
		)

	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	if controls_enabled and event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


	if controls_enabled and Input.is_action_just_pressed("ui_accept") and is_on_floor():
		velocity.y = JUMP_VELOCITY

	var input_dir = Vector2.ZERO
	if controls_enabled:
		input_dir = Input.get_vector(
			"ui_left",
			"ui_right",
			"ui_up",
			"ui_down"
		)
func _physics_process(delta: float) -> void:
	if get_tree().paused:
		return

	camera.rotation.y = (
		PI if controls_enabled and Input.is_action_pressed("look_behind") else 0.0
	)
	if controls_enabled and Input.is_action_just_pressed("interact"):
		interact_requested.emit()

	if not is_on_floor():
		velocity.y -= gravity * delta
	elif velocity.y < 0.0:
		velocity.y = 0.0

	if controls_enabled and Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = jump_velocity

	var input_dir := Vector2.ZERO
	if controls_enabled:
		input_dir = Input.get_vector(
			"move_left",
			"move_right",
			"move_forward",
			"move_back"
		)

	var direction := (
		global_transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)
	).normalized()
	if direction.length_squared() > 0.0:
		velocity.x = direction.x * speed
		velocity.z = direction.z * speed
	else:
		velocity.x = move_toward(velocity.x, 0.0, speed * 8.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, speed * 8.0 * delta)

	move_and_slide()


func set_controls_enabled(enabled: bool) -> void:
	controls_enabled = enabled
	if not enabled:
		velocity.x = 0.0
		velocity.z = 0.0


func toggle_pause_menu() -> void:
	if pause_layer.visible:
		_close_pause_menu()
		return

	pause_layer.show()
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _build_pause_menu() -> void:
	pause_layer = CanvasLayer.new()
	pause_layer.name = "PauseMenu"
	pause_layer.layer = 20
	pause_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(pause_layer)

	var dimmer := ColorRect.new()
	dimmer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dimmer.color = Color(0.0, 0.0, 0.0, 0.72)
	dimmer.mouse_filter = Control.MOUSE_FILTER_STOP
	pause_layer.add_child(dimmer)

	pause_panel = PanelContainer.new()
	pause_panel.set_anchors_preset(Control.PRESET_CENTER)
	pause_panel.position = Vector2(-180.0, -150.0)
	pause_panel.size = Vector2(360.0, 300.0)
	pause_layer.add_child(pause_panel)

	var contents := VBoxContainer.new()
	contents.add_theme_constant_override("separation", 14)
	contents.add_theme_constant_override("margin_left", 24)
	contents.add_theme_constant_override("margin_right", 24)
	contents.add_theme_constant_override("margin_top", 22)
	contents.add_theme_constant_override("margin_bottom", 22)
	pause_panel.add_child(contents)

	var title := Label.new()
	title.text = "PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	contents.add_child(title)

	var resume_button := Button.new()
	resume_button.text = "Resume"
	resume_button.pressed.connect(_close_pause_menu)
	contents.add_child(resume_button)

	var restart_button := Button.new()
	restart_button.text = "Restart Level"
	restart_button.pressed.connect(_restart_level)
	contents.add_child(restart_button)

	var exit_button := Button.new()
	exit_button.text = "Exit Game"
	exit_button.pressed.connect(_exit_game)
	contents.add_child(exit_button)

	pause_layer.hide()


func _close_pause_menu() -> void:
	pause_layer.hide()
	get_tree().paused = false
	Input.mouse_mode = (
		Input.MOUSE_MODE_CAPTURED if controls_enabled else Input.MOUSE_MODE_VISIBLE
	)


func _restart_level() -> void:
	get_tree().paused = false
	var error := get_tree().reload_current_scene()
	if error != OK:
		push_error("Could not restart the current level (error %d)." % error)


func _exit_game() -> void:
	get_tree().paused = false
	get_tree().quit()


func _add_physical_key(action_name: String, key: Key) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name)

	for existing_event in InputMap.action_get_events(action_name):
		if (
			existing_event is InputEventKey
			and (existing_event as InputEventKey).physical_keycode == key
		):
			return

	var key_event := InputEventKey.new()
	key_event.physical_keycode = key
	InputMap.action_add_event(action_name, key_event)
