
extends Node3D

# --------------------------------------------------
# LILY STATES
# --------------------------------------------------

enum LilyState {
	IDLE,
	WALK,
	RUN,
	FLOAT
}

# --------------------------------------------------
# REFERENCES
# --------------------------------------------------

@export_group("Characters")
@export var player: CharacterBody3D
@export var lily: CharacterBody3D

@export_group("UI")
@export var dialogue: CanvasLayer

@export_group("Door")
@export var door: Node3D

# --------------------------------------------------
# GAMEPLAY SETTINGS
# --------------------------------------------------

@export var interaction_distance: float = 2.5
@export var follow_distance: float = 1.4
@export var follow_speed: float = 1.8

@export var story_min_time: float = 15.0
@export var story_max_time: float = 25.0
@export var dialogue_duration: float = 6.0

# --------------------------------------------------
# DOOR SETTINGS
# --------------------------------------------------

@export var door_interaction_distance: float = 3.0
@export var correct_code: String = "1913"
@export_file("*.tscn") var next_scene: String = "res://Scenes/escaped.tscn"

# --------------------------------------------------
# INTERNAL VARIABLES
# --------------------------------------------------

var navigation_agent: NavigationAgent3D

var door_prompt: Label
var keypad_layer: CanvasLayer
var code_input: LineEdit
var keypad_message: Label

var keypad_open: bool = false
var is_talking: bool = false
var game_finished: bool = false

var dialogue_timer: float = 0.0
var story_timer: float = 0.0
var next_story_time: float = 20.0

var used_hints: Array[String] = []

# --------------------------------------------------
# PLANETARY HINTS
# --------------------------------------------------

const PLANETARY_HINTS: Array[String] = [
	"Mercury is the smallest planet, but its day lasts longer than its year.",
	"One planet rotates in the opposite direction to most planets. It is named after the Roman goddess of beauty.",
	"Only one known planet has liquid oceans on its surface and an atmosphere that supports life.",
	"Mars has a rusty appearance and is home to a volcano taller than any mountain on Earth.",
	"One giant planet has a storm that has lasted for centuries.",
	"Saturn's rings are made mostly of ice and rock, and the planet is less dense than water."
]

# --------------------------------------------------
# LILY STORIES
# --------------------------------------------------

const LILY_STORIES: Array[String] = [
	"Sometimes I wonder what the world looks like beyond these walls.",
	"I used to look at the stars and imagine that every planet held a different secret.",
	"People think the silence here is peaceful. It isn't.",
	"I remember looking up at the night sky. I always wondered what was waiting out there.",
	"Some secrets are hidden in places nobody thinks to look.",
	"Keep going. I have a feeling the answers are closer than you think."
]

# --------------------------------------------------
# READY
# --------------------------------------------------

func _ready() -> void:
	randomize()

	if player == null:
		player = get_node_or_null("Player") as CharacterBody3D

	if lily == null:
		lily = get_node_or_null("Ghost_Lily") as CharacterBody3D

	if dialogue == null:
		dialogue = get_node_or_null("GhostDialogue") as CanvasLayer

	if door == null:
		door = get_node_or_null("Sketchfab_Scene") as Node3D

	if player == null:
		push_error("Level Three: Player reference is missing.")
		return

	if lily == null:
		push_error("Level Three: Lily reference is missing.")
		return

	if dialogue == null:
		push_error("Level Three: GhostDialogue reference is missing.")
		return

	if door == null:
		push_error("Level Three: Door reference is missing.")
		return

	navigation_agent = lily.get_node_or_null("NavigationAgent3D") as NavigationAgent3D

	if navigation_agent == null:
		push_error("Lily needs a NavigationAgent3D child.")
		return

	dialogue.call("hide_message")

	_create_door_prompt()
	_create_keypad()
	_schedule_next_story()


# --------------------------------------------------
# PHYSICS PROCESS
# --------------------------------------------------

func _physics_process(_delta: float) -> void:
	if player == null or lily == null or game_finished:
		return

	_update_lily()


# --------------------------------------------------
# PROCESS
# --------------------------------------------------

func _process(delta: float) -> void:
	if game_finished:
		return

	_update_door_prompt()

	if keypad_open:
		return

	if is_talking:
		dialogue_timer -= delta

		if dialogue_timer <= 0.0:
			is_talking = false
			dialogue_timer = 0.0

			if dialogue != null:
				dialogue.call("hide_message")

		return

	_update_stories(delta)


# --------------------------------------------------
# INPUT
# DIRECT E KEY DETECTION
# --------------------------------------------------

func _input(event: InputEvent) -> void:
	if game_finished:
		return

	# Close the keypad with Escape.
	if keypad_open:
		var cancel_pressed := event.is_action_pressed("ui_cancel")

		if event is InputEventKey:
			if event.pressed and not event.echo:
				cancel_pressed = cancel_pressed or event.keycode == KEY_ESCAPE

		if cancel_pressed:
			_close_keypad()
			get_viewport().set_input_as_handled()

		return

	# Detect E directly, without requiring an Input Map action.
	var interact_pressed := event.is_action_pressed("interact")

	if event is InputEventKey:
		if event.pressed and not event.echo:
			if event.keycode == KEY_E or event.physical_keycode == KEY_E:
				interact_pressed = true

	if not interact_pressed:
		return

	# Door interaction has priority over Lily.
	if _is_near_door():
		_open_keypad()
		get_viewport().set_input_as_handled()
		return

	# Otherwise interact with Lily.
	if _is_near_lily():
		_give_random_hint()
		get_viewport().set_input_as_handled()


# --------------------------------------------------
# LILY MOVEMENT
# --------------------------------------------------

func _update_lily() -> void:
	if navigation_agent == null:
		return

	if is_talking or keypad_open:
		_stop_lily()
		_set_lily_state(LilyState.FLOAT)
		return

	var follow_target := player.global_position - player.global_transform.basis.z * follow_distance
	follow_target.y = lily.global_position.y

	var distance := _xz_distance(
		lily.global_position,
		follow_target
	)

	if distance <= follow_distance:
		_stop_lily()
		_set_lily_state(LilyState.IDLE)
	else:
		_set_lily_state(LilyState.WALK)
		navigation_agent.target_position = follow_target
		_move_lily_toward_target(follow_speed)


func _move_lily_toward_target(speed: float) -> void:
	var next_position := navigation_agent.get_next_path_position()

	var direction := next_position - lily.global_position
	direction.y = 0.0

	if direction.length() <= 0.05:
		lily.velocity.x = 0.0
		lily.velocity.z = 0.0
	else:
		direction = direction.normalized()

		lily.velocity.x = direction.x * speed
		lily.velocity.z = direction.z * speed

		lily.look_at(
			lily.global_position - direction,
			Vector3.UP
		)

	lily.move_and_slide()


func _stop_lily() -> void:
	lily.velocity.x = 0.0
	lily.velocity.z = 0.0
	lily.move_and_slide()


func _set_lily_state(state: int) -> void:
	if lily != null and lily.has_method("change_state"):
		lily.call("change_state", state)


func _xz_distance(first: Vector3, second: Vector3) -> float:
	return Vector2(
		first.x - second.x,
		first.z - second.z
	).length()


# --------------------------------------------------
# LILY INTERACTION
# --------------------------------------------------

func _is_near_lily() -> bool:
	if player == null or lily == null:
		return false

	return player.global_position.distance_to(
		lily.global_position
	) <= interaction_distance


func _give_random_hint() -> void:
	if used_hints.size() >= 3:
		_show_lily_message(
			"I've already shared my three clues. Think carefully about what I've told you.",
			dialogue_duration
		)
		return

	var available_hints: Array[String] = []

	for hint in PLANETARY_HINTS:
		if not used_hints.has(hint):
			available_hints.append(hint)

	if available_hints.is_empty():
		return

	var selected_hint: String = available_hints.pick_random()
	used_hints.append(selected_hint)

	_show_lily_message(
		selected_hint,
		dialogue_duration
	)


# --------------------------------------------------
# AUTOMATIC LILY STORIES
# --------------------------------------------------

func _update_stories(delta: float) -> void:
	if is_talking or keypad_open:
		return

	story_timer += delta

	if story_timer >= next_story_time:
		story_timer = 0.0

		_schedule_next_story()

		_show_lily_message(
			LILY_STORIES.pick_random(),
			dialogue_duration
		)


func _schedule_next_story() -> void:
	next_story_time = randf_range(
		story_min_time,
		story_max_time
	)


# --------------------------------------------------
# LILY DIALOGUE
# --------------------------------------------------

func _show_lily_message(message: String, duration: float) -> void:
	if is_talking:
		return

	is_talking = true
	dialogue_timer = duration

	_set_lily_state(LilyState.FLOAT)

	if dialogue != null:
		dialogue.call("show_hint", message)


# --------------------------------------------------
# DOOR DISTANCE
# --------------------------------------------------

func _is_near_door() -> bool:
	if player == null or door == null:
		return false

	var player_position := Vector2(
		player.global_position.x,
		player.global_position.z
	)

	var door_position := Vector2(
		door.global_position.x,
		door.global_position.z
	)

	return player_position.distance_to(
		door_position
	) <= door_interaction_distance


# --------------------------------------------------
# DOOR PROMPT
# --------------------------------------------------

func _create_door_prompt() -> void:
	var canvas := CanvasLayer.new()
	canvas.name = "DoorPromptLayer"
	add_child(canvas)

	door_prompt = Label.new()
	door_prompt.name = "DoorPrompt"
	door_prompt.text = "Press E to enter the code"

	door_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	door_prompt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	door_prompt.add_theme_font_size_override("font_size", 24)

	door_prompt.anchor_left = 0.2
	door_prompt.anchor_right = 0.8
	door_prompt.anchor_top = 0.78
	door_prompt.anchor_bottom = 0.88

	canvas.add_child(door_prompt)
	door_prompt.hide()


func _update_door_prompt() -> void:
	if door_prompt == null:
		return

	if not keypad_open and _is_near_door():
		door_prompt.show()
	else:
		door_prompt.hide()


# --------------------------------------------------
# CREATE KEYPAD
# --------------------------------------------------

func _create_keypad() -> void:
	keypad_layer = CanvasLayer.new()
	keypad_layer.name = "DoorKeypadLayer"
	add_child(keypad_layer)

	var panel := PanelContainer.new()
	panel.name = "KeypadPanel"
	panel.custom_minimum_size = Vector2(360, 220)

	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-180, -110)

	keypad_layer.add_child(panel)

	var vertical_box := VBoxContainer.new()
	vertical_box.add_theme_constant_override("separation", 12)

	panel.add_child(vertical_box)

	var title := Label.new()
	title.text = "ENTER THE DOOR CODE"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)

	vertical_box.add_child(title)

	var instruction := Label.new()
	instruction.text = "Enter the four-digit code to continue."
	instruction.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	vertical_box.add_child(instruction)

	code_input = LineEdit.new()
	code_input.placeholder_text = "Enter code..."
	code_input.max_length = 4
	code_input.alignment = HORIZONTAL_ALIGNMENT_CENTER
	code_input.add_theme_font_size_override("font_size", 24)

	code_input.text_submitted.connect(_on_code_submitted)

	vertical_box.add_child(code_input)

	keypad_message = Label.new()
	keypad_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	vertical_box.add_child(keypad_message)

	var button_row := HBoxContainer.new()
	button_row.alignment = BoxContainer.ALIGNMENT_CENTER

	vertical_box.add_child(button_row)

	var submit_button := Button.new()
	submit_button.text = "UNLOCK"
	submit_button.pressed.connect(_submit_code)

	button_row.add_child(submit_button)

	var cancel_button := Button.new()
	cancel_button.text = "CANCEL"
	cancel_button.pressed.connect(_close_keypad)

	button_row.add_child(cancel_button)

	keypad_layer.hide()


# --------------------------------------------------
# OPEN KEYPAD
# --------------------------------------------------

func _open_keypad() -> void:
	if keypad_open or game_finished:
		return

	keypad_open = true

	keypad_layer.show()
	door_prompt.hide()

	code_input.text = ""
	keypad_message.text = ""

	code_input.grab_focus()

	_stop_lily()
	_set_lily_state(LilyState.FLOAT)


# --------------------------------------------------
# CLOSE KEYPAD
# --------------------------------------------------

func _close_keypad() -> void:
	keypad_open = false
	keypad_layer.hide()

	if is_talking:
		_set_lily_state(LilyState.FLOAT)
	else:
		_set_lily_state(LilyState.IDLE)


# --------------------------------------------------
# CODE VALIDATION
# --------------------------------------------------

func _on_code_submitted(_submitted_text: String) -> void:
	_submit_code()


func _submit_code() -> void:
	if not keypad_open or game_finished:
		return

	var entered_code := code_input.text.strip_edges()

	if entered_code == correct_code:
		keypad_message.text = "ACCESS GRANTED"
		game_finished = true

		var result := get_tree().change_scene_to_file(next_scene)

		if result != OK:
			game_finished = false
			keypad_message.text = "Could not load the next scene."
			push_error("Could not load scene: " + next_scene)

	else:
		keypad_message.text = "INCORRECT CODE. TRY AGAIN."
		code_input.text = ""
		code_input.grab_focus()
