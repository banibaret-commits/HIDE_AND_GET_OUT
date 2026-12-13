extends Node3D

enum LilyState {
	IDLE,
	WALK,
	RUN,
	FLOAT
}

const LEVEL_TWO_SCENE := "res://Scenes/level_two.tscn"
const EXIT_CODE := "6528"
const HINTS: Array[String] = [
	"The heading on the wall is LOST. Use those letters in that order.",
	"Count each letter in LOST in the sentence beneath the heading.",
	"The four-digit door code is 6528."
]
const STORIES: Array[String] = [
	"I used to collect little things I found in the forest. I wonder where they are now.",
	"I once got lost during a camping trip. It was quite an adventure!",
	"I always wanted to become a detective. I loved solving mysteries."
]
@onready var first_floor: Node3D = $First_Floor
@onready var player: CharacterBody3D = $Player
@onready var lily: CharacterBody3D = $Ghost_Lily
@onready var door_leaf: Node3D = $Door/Sketchfab_model/edda2754bf9e423fadf709f11c24ee52_fbx/RootNode/door
@onready var door_mesh: MeshInstance3D = door_leaf.get_node("door") as MeshInstance3D
@onready var door_blocker: CollisionShape3D = door_mesh.get_node(
	"StaticBody3D/CollisionShape3D"
) as CollisionShape3D
@onready var navigation_agent: NavigationAgent3D = lily.get_node_or_null(
	"NavigationAgent3D"
) as NavigationAgent3D

var door_light: OmniLight3D
var hud: CanvasLayer
var status_label: Label
var prompt_label: Label
var dialogue_label: Label
var puzzle_panel: PanelContainer
var answer_input: LineEdit
var puzzle_feedback_label: Label
var hint_button: Button

var puzzle_open: bool = false
var door_transition_started: bool = false
var hint_count: int = 0
var puzzle_hint_timer: float = 0.0
var is_talking: bool = false
var dialogue_timer: float = 0.0
var story_timer: float = 0.0
var next_story_time: float = 60.0


func _ready() -> void:
	randomize()
	_build_hud()
	_create_door_light()

	player.call("set_controls_enabled", true)
	next_story_time = randf_range(45.0, 75.0)

	if navigation_agent == null:
		push_error("Lily needs a NavigationAgent3D child in level_one.")
	else:
		await get_tree().physics_frame
		var map_rid := navigation_agent.get_navigation_map()
		while map_rid.is_valid() and NavigationServer3D.map_get_iteration_id(map_rid) == 0:
			await get_tree().physics_frame

	status_label.text = "Find the wall clue, then enter its code at the exit."
	_refresh_prompt()


func _physics_process(delta: float) -> void:
	_keep_inside_first_floor(player)
	_keep_inside_first_floor(lily)
	_update_lily()
	_update_hints_and_stories(delta)
	_refresh_prompt()


func _process(delta: float) -> void:
	if not is_talking:
		return

	dialogue_timer -= delta
	if dialogue_timer <= 0.0:
		is_talking = false
		dialogue_label.hide()


func _unhandled_input(event: InputEvent) -> void:
	if door_transition_started:
		return

	if puzzle_open:
		if event.is_action_pressed("ui_cancel"):
			_close_puzzle()
			get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed("interact") and _is_near_door():
		_open_puzzle()
		get_viewport().set_input_as_handled()


func _build_hud() -> void:
	hud = CanvasLayer.new()
	hud.name = "LevelOneHUD"
	add_child(hud)

	status_label = Label.new()
	status_label.position = Vector2(24, 20)
	status_label.size = Vector2(1000, 56)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.add_theme_font_size_override("font_size", 20)
	status_label.add_theme_color_override("font_color", Color.WHITE)
	hud.add_child(status_label)

	var controls_label := Label.new()
	controls_label.text = "WASD / Arrows: move   Mouse: look   E: interact   Esc: release mouse"
	controls_label.position = Vector2(24, 76)
	controls_label.size = Vector2(900, 30)
	controls_label.add_theme_font_size_override("font_size", 16)
	controls_label.add_theme_color_override("font_color", Color.WHITE)
	hud.add_child(controls_label)

	var crosshair := Label.new()
	crosshair.text = "+"
	crosshair.set_anchors_preset(Control.PRESET_CENTER)
	crosshair.position = Vector2(-8, -14)
	crosshair.size = Vector2(16, 28)
	crosshair.add_theme_font_size_override("font_size", 24)
	crosshair.add_theme_color_override("font_color", Color.WHITE)
	hud.add_child(crosshair)

	prompt_label = Label.new()
	prompt_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	prompt_label.position = Vector2(-360, -84)
	prompt_label.size = Vector2(720, 42)
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt_label.add_theme_font_size_override("font_size", 20)
	prompt_label.add_theme_color_override("font_color", Color.WHITE)
	hud.add_child(prompt_label)

	dialogue_label = Label.new()
	dialogue_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	dialogue_label.position = Vector2(-500, -150)
	dialogue_label.size = Vector2(1000, 54)
	dialogue_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dialogue_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialogue_label.add_theme_font_size_override("font_size", 20)
	dialogue_label.add_theme_color_override("font_color", Color(0.82, 0.94, 1.0))
	dialogue_label.hide()
	hud.add_child(dialogue_label)

	puzzle_panel = PanelContainer.new()
	puzzle_panel.set_anchors_preset(Control.PRESET_CENTER)
	puzzle_panel.position = Vector2(-330, -205)
	puzzle_panel.size = Vector2(660, 410)
	puzzle_panel.visible = false
	hud.add_child(puzzle_panel)

	var puzzle_contents := VBoxContainer.new()
	puzzle_contents.add_theme_constant_override("separation", 14)
	puzzle_contents.add_theme_constant_override("margin_left", 24)
	puzzle_contents.add_theme_constant_override("margin_right", 24)
	puzzle_contents.add_theme_constant_override("margin_top", 20)
	puzzle_contents.add_theme_constant_override("margin_bottom", 20)
	puzzle_panel.add_child(puzzle_contents)

	var heading := Label.new()
	heading.text = "THE LOCKED EXIT"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 26)
	puzzle_contents.add_child(heading)

	var instructions := Label.new()
	instructions.text = "Read the wall clue and enter the four-digit code."
	instructions.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	instructions.add_theme_font_size_override("font_size", 18)
	puzzle_contents.add_child(instructions)

	answer_input = LineEdit.new()
	answer_input.placeholder_text = "Four-digit code"
	answer_input.max_length = 4
	answer_input.alignment = HORIZONTAL_ALIGNMENT_CENTER
	answer_input.add_theme_font_size_override("font_size", 22)
	answer_input.text_submitted.connect(_submit_answer)
	puzzle_contents.add_child(answer_input)

	puzzle_feedback_label = Label.new()
	puzzle_feedback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	puzzle_feedback_label.add_theme_font_size_override("font_size", 16)
	puzzle_contents.add_child(puzzle_feedback_label)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	puzzle_contents.add_child(buttons)

	var submit_button := Button.new()
	submit_button.text = "Unlock"
	submit_button.pressed.connect(_submit_current_answer)
	buttons.add_child(submit_button)

	hint_button = Button.new()
	hint_button.pressed.connect(_give_hint)
	buttons.add_child(hint_button)

	var close_button := Button.new()
	close_button.text = "Close"
	close_button.pressed.connect(_close_puzzle)
	buttons.add_child(close_button)

	_update_hint_button()


func _create_door_light() -> void:
	door_light = OmniLight3D.new()
	door_light.name = "DoorUnlockLight"
	door_light.omni_range = 6.0
	door_light.light_energy = 0.0
	add_child(door_light)
	door_light.global_position = door_leaf.global_position + Vector3(0.0, 1.0, -0.5)


func _keep_inside_first_floor(body: CharacterBody3D) -> void:
	var local_position := first_floor.to_local(body.global_position)
	var bounded_position := Vector3(
		clampf(local_position.x, -8.7, 8.4),
		local_position.y,
		clampf(local_position.z, -14.2, 14.2)
	)
	if bounded_position == local_position:
		return

	body.global_position = first_floor.to_global(bounded_position)
	body.velocity.x = 0.0
	body.velocity.z = 0.0


func _open_puzzle() -> void:
	puzzle_open = true
	puzzle_hint_timer = 0.0
	answer_input.text = ""
	puzzle_feedback_label.text = ""
	puzzle_panel.show()
	prompt_label.hide()
	player.call("set_controls_enabled", false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	answer_input.grab_focus()


func _close_puzzle() -> void:
	puzzle_open = false
	puzzle_panel.hide()
	prompt_label.show()
	player.call("set_controls_enabled", true)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _submit_current_answer() -> void:
	_submit_answer(answer_input.text)


func _submit_answer(answer: String) -> void:
	if not puzzle_open or door_transition_started:
		return
	if answer.length() != EXIT_CODE.length() or not answer.is_valid_int():
		puzzle_feedback_label.text = "Enter exactly four digits."
		return
	if answer != EXIT_CODE:
		puzzle_feedback_label.text = "That code is incorrect. Check the wall clue and try again."
		answer_input.select_all()
		return

	door_transition_started = true
	puzzle_open = false
	puzzle_panel.hide()
	prompt_label.hide()
	status_label.text = "Correct. The door is opening..."
	player.call("set_controls_enabled", false)
	door_blocker.set_deferred("disabled", true)

	var glow_material := StandardMaterial3D.new()
	glow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	glow_material.albedo_color = Color(1.0, 1.0, 1.0, 0.2)
	glow_material.emission_enabled = true
	glow_material.emission = Color.WHITE
	glow_material.emission_energy_multiplier = 2.0
	door_mesh.material_overlay = glow_material

	var tween := create_tween()
	tween.tween_property(door_leaf, "rotation:y", -PI * 0.5, 0.9)
	tween.parallel().tween_property(door_light, "light_energy", 4.0, 0.9)
	await tween.finished
	await get_tree().create_timer(1.0).timeout

	var scene_error := get_tree().change_scene_to_file(LEVEL_TWO_SCENE)
	if scene_error != OK:
		door_transition_started = false
		status_label.text = "The door opened, but level two could not load (error %d)." % scene_error
		push_error("Could not load %s (error %d)." % [LEVEL_TWO_SCENE, scene_error])
		player.call("set_controls_enabled", true)


func _is_near_door() -> bool:
	return player.global_position.distance_to(door_leaf.global_position) <= 3.0


func _refresh_prompt() -> void:
	if puzzle_open or door_transition_started:
		prompt_label.hide()
	elif _is_near_door():
		prompt_label.text = "Press E to enter the door code."
		prompt_label.show()
	else:
		prompt_label.text = "Find the wall clue and the locked exit."
		prompt_label.show()


func _update_lily() -> void:
	if navigation_agent == null:
		_stop_lily()
		return
	if is_talking:
		_stop_lily()
		return

	var follow_target := player.global_position - player.global_transform.basis.z * 1.4
	follow_target.y = lily.global_position.y
	if _xz_distance(lily.global_position, follow_target) <= 1.4:
		_stop_lily()
		_set_lily_state(LilyState.IDLE)
	else:
		_set_lily_state(LilyState.WALK)
		navigation_agent.target_position = follow_target
		_move_lily_toward_target(1.8)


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
		lily.look_at(lily.global_position - direction, Vector3.UP)
	lily.move_and_slide()


func _stop_lily() -> void:
	lily.velocity = Vector3.ZERO
	lily.move_and_slide()


func _update_hints_and_stories(delta: float) -> void:
	if puzzle_open and not is_talking:
		puzzle_hint_timer += delta
		if hint_count < HINTS.size() and puzzle_hint_timer >= 18.0:
			_give_hint()
			puzzle_hint_timer = 0.0
		return

	if is_talking or puzzle_open:
		return

	story_timer += delta
	if story_timer >= next_story_time:
		story_timer = 0.0
		next_story_time = randf_range(60.0, 100.0)
		_show_lily_message(STORIES.pick_random(), 6.0)


func _give_hint() -> void:
	if hint_count >= HINTS.size():
		puzzle_feedback_label.text = "Lily has shared all three of her hints."
		return
	_show_lily_message(HINTS[hint_count], 7.0)
	hint_count += 1
	_update_hint_button()


func _update_hint_button() -> void:
	if hint_button != null:
		hint_button.text = "Ask Lily for a hint (%d/3)" % hint_count


func _show_lily_message(message: String, duration: float) -> void:
	is_talking = true
	dialogue_timer = duration
	dialogue_label.text = "Lily: " + message
	dialogue_label.show()
	_set_lily_state(LilyState.FLOAT)


func _set_lily_state(state: int) -> void:
	if lily.has_method("change_state"):
		lily.call("change_state", state)


func _xz_distance(first: Vector3, second: Vector3) -> float:
	return Vector2(first.x - second.x, first.z - second.z).length()
