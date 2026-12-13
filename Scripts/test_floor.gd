extends Node3D

enum LilyState {
	IDLE,
	WALK,
	RUN,
	FLOAT
}

enum HunterState {
	IDLE,
	WALKING,
	CHASING,
	ATTACKING,
	END
}

@export_group("Characters")
@export var player: CharacterBody3D
@export var lily: CharacterBody3D
@export var hunter: CharacterBody3D

@export_group("Areas")
@export var door_area: Area3D
@export var hunter_sight_area: Area3D
@export var safe_zones: Array[Area3D] = []
@export var patrol_points: Array[Marker3D] = []
@export var dialogue: CanvasLayer

@export_group("Gameplay")
@export var interaction_distance: float = 2.5
@export var hint_delay: float = 18.0
@export var safe_zone_wait_time: float = 3.0

const PUZZLE_TITLES: Array[String] = ["LILY", "MOON", "HOME", "DARK"]
const PASSAGE_FILLER_WORDS: Array[String] = [
	"the", "was", "by", "out", "from", "near", "green", "small",
	"quiet", "still", "under", "a", "to", "for", "up", "and"
]
const PUZZLE_HINTS: Array[String] = [
	"Read the four-letter title from left to right. Those are the letters you need to count.",
	"Count each title letter in the passage, ignoring upper- and lowercase. A letter can appear more than once in the title.",
	"Write the four counts in title order. Each count is a single digit."
]
const LILY_STORIES: Array[String] = [
	"I used to collect little things I found in the forest. I wonder where they are now.",
	"I once got lost during a camping trip. It was quite an adventure!",
	"I always wanted to become a detective. I loved solving mysteries."
]
const SAFE_ZONE_POSITIONS: Array[Vector3] = [
	Vector3(-3.0, 1.5, 0.4),
	Vector3(2.9, 1.5, 0.7),
	Vector3(-2.2, 1.5, 4.0),
	Vector3(2.3, 1.5, -3.1)
]

var navigation_agent: NavigationAgent3D
var hud: CanvasLayer
var status_label: Label
var prompt_label: Label
var puzzle_panel: PanelContainer
var puzzle_title_label: Label
var passage_label: Label
var answer_input: LineEdit
var puzzle_feedback_label: Label
var end_panel: PanelContainer

var puzzle_title: String
var puzzle_passage: String
var puzzle_code: String
var puzzle_open: bool = false
var door_unlocked: bool = false
var game_finished: bool = false

var selected_safe_zone: Area3D
var hunter_detected: bool = false
var guiding_player: bool = false
var player_reached_safe_zone: bool = false
var safe_zone_timer: float = 0.0

var hint_count: int = 0
var puzzle_time: float = 0.0
var is_talking: bool = false
var dialogue_timer: float = 0.0
var story_timer: float = 0.0
var next_story_time: float = 60.0


func _ready() -> void:
	randomize()
	_generate_puzzle()
	_build_hud()

	if player == null or lily == null or hunter == null:
		push_error("Assign the player, Lily, and hunter in Test_Floor.")
		return
	if door_area == null or safe_zones.size() != SAFE_ZONE_POSITIONS.size():
		push_error("Assign the exit area and all four safe zones in Test_Floor.")
		return

	navigation_agent = lily.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if navigation_agent == null:
		push_error("Lily needs a NavigationAgent3D child.")
		return

	_configure_safe_zones()
	_create_exit_door()
	player.set_meta("is_safe", false)
	player.call("set_controls_enabled", true)

	if hunter.has_method("configure_for_game"):
		hunter.call("configure_for_game", player, safe_zones[0], patrol_points)
		hunter.call("start_hunt")
	else:
		push_error("The Hunter node needs the hunter.gd controller.")
		return

	if not hunter.has_signal("player_caught"):
		push_error("The Hunter controller needs to emit player_caught.")
		return
	if not hunter.is_connected("player_caught", _on_player_caught):
		hunter.connect("player_caught", _on_player_caught)

	next_story_time = randf_range(45.0, 75.0)
	status_label.text = "Find the locked exit. Solve its letter-count puzzle, and stay out of the Hunter's sight."
	_refresh_prompt()


func _physics_process(delta: float) -> void:
	if player == null or lily == null or hunter == null or game_finished:
		return

	_update_hunter_state(delta)
	_update_safe_zone_visuals()
	_update_lily()
	_update_hints_and_stories(delta)
	_refresh_prompt()


func _unhandled_input(event: InputEvent) -> void:
	if game_finished:
		return
	if puzzle_open:
		if event.is_action_pressed("ui_cancel"):
			_close_puzzle()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("interact") and _is_near_exit():
		if door_unlocked:
			_show_end_screen("FIRST FLOOR CLEARED", "You unlocked the exit and escaped the first-floor room.")
		else:
			_open_puzzle()
		get_viewport().set_input_as_handled()


func _configure_safe_zones() -> void:
	for index in range(safe_zones.size()):
		var zone := safe_zones[index]
		if zone == null:
			push_error("A safe zone is missing.")
			continue

		zone.position = SAFE_ZONE_POSITIONS[index]
		zone.monitoring = true
		zone.collision_mask |= player.collision_layer

		var shape_node := zone.get_node_or_null("CollisionShape3D") as CollisionShape3D
		if shape_node == null:
			push_error("Each safe zone needs a CollisionShape3D child.")
			continue

		var shape := BoxShape3D.new()
		shape.size = Vector3(2.4, 3.4, 2.4)
		shape_node.shape = shape
		shape_node.position = Vector3.ZERO
		_add_safe_zone_visual(zone)


func _add_safe_zone_visual(zone: Area3D) -> void:
	var visual := MeshInstance3D.new()
	visual.name = "SafeZoneVisual"
	var mesh := BoxMesh.new()
	mesh.size = Vector3(2.4, 3.4, 2.4)
	visual.mesh = mesh

	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(0.2, 0.65, 1.0, 0.16)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	visual.material_override = material
	zone.add_child(visual)


func _create_exit_door() -> void:
	var leaf := Node3D.new()
	leaf.name = "DoorLeaf"
	leaf.position = Vector3(-0.65, 0.2, 0.0)
	door_area.add_child(leaf)

	var mesh_instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(1.3, 2.0, 0.16)
	mesh_instance.mesh = mesh
	mesh_instance.position = Vector3(0.65, 0.0, 0.0)

	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.18, 0.1, 0.07)
	material.roughness = 0.85
	mesh_instance.material_override = material
	leaf.add_child(mesh_instance)

	var blocker := StaticBody3D.new()
	blocker.name = "DoorBlocker"
	leaf.add_child(blocker)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = mesh.size
	collision.shape = shape
	collision.position = mesh_instance.position
	blocker.add_child(collision)


func _build_hud() -> void:
	hud = CanvasLayer.new()
	hud.name = "FirstFloorHUD"
	add_child(hud)

	status_label = Label.new()
	status_label.position = Vector2(24, 20)
	status_label.size = Vector2(900, 60)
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
	prompt_label.position = Vector2(-320, -80)
	prompt_label.size = Vector2(640, 42)
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt_label.add_theme_font_size_override("font_size", 20)
	prompt_label.add_theme_color_override("font_color", Color.WHITE)
	hud.add_child(prompt_label)

	puzzle_panel = PanelContainer.new()
	puzzle_panel.set_anchors_preset(Control.PRESET_CENTER)
	puzzle_panel.position = Vector2(-360, -245)
	puzzle_panel.size = Vector2(720, 490)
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
	instructions.text = "Count each title letter in the passage. Ignore case and enter the four counts in title order."
	instructions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	instructions.add_theme_font_size_override("font_size", 17)
	puzzle_contents.add_child(instructions)

	puzzle_title_label = Label.new()
	puzzle_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	puzzle_title_label.add_theme_font_size_override("font_size", 24)
	puzzle_contents.add_child(puzzle_title_label)

	passage_label = Label.new()
	passage_label.custom_minimum_size = Vector2(0, 120)
	passage_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	passage_label.add_theme_font_size_override("font_size", 19)
	puzzle_contents.add_child(passage_label)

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

	var close_button := Button.new()
	close_button.text = "Close"
	close_button.pressed.connect(_close_puzzle)
	buttons.add_child(close_button)

	end_panel = PanelContainer.new()
	end_panel.set_anchors_preset(Control.PRESET_CENTER)
	end_panel.position = Vector2(-260, -130)
	end_panel.size = Vector2(520, 260)
	end_panel.visible = false
	hud.add_child(end_panel)

	var end_contents := VBoxContainer.new()
	end_contents.alignment = BoxContainer.ALIGNMENT_CENTER
	end_contents.add_theme_constant_override("separation", 16)
	end_panel.add_child(end_contents)

	var end_title := Label.new()
	end_title.name = "EndTitle"
	end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	end_title.add_theme_font_size_override("font_size", 32)
	end_contents.add_child(end_title)

	var end_message := Label.new()
	end_message.name = "EndMessage"
	end_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	end_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	end_message.add_theme_font_size_override("font_size", 18)
	end_contents.add_child(end_message)

	var restart_button := Button.new()
	restart_button.text = "Play again"
	restart_button.pressed.connect(_restart_floor)
	end_contents.add_child(restart_button)


func _generate_puzzle() -> void:
	puzzle_title = PUZZLE_TITLES.pick_random()
	var unique_letters: Array[String] = []
	for title_index in range(puzzle_title.length()):
		var title_letter := puzzle_title.substr(title_index, 1)
		if not unique_letters.has(title_letter):
			unique_letters.append(title_letter)

	var counts: Dictionary = {}
	for letter in unique_letters:
		counts[letter] = randi_range(1, 5)

	var tokens: Array[String] = []
	for letter in unique_letters:
		for _occurrence in range(counts[letter]):
			tokens.append(letter)

	var filler_words: Array[String] = []
	for word in PASSAGE_FILLER_WORDS:
		var contains_title_letter := false
		for letter in unique_letters:
			if word.to_upper().contains(letter):
				contains_title_letter = true
				break
		if not contains_title_letter:
			filler_words.append(word)

	for _word in range(12):
		if not filler_words.is_empty():
			tokens.append(filler_words.pick_random())
	tokens.shuffle()
	puzzle_passage = " ".join(PackedStringArray(tokens))

	puzzle_code = ""
	for code_index in range(puzzle_title.length()):
		var code_letter := puzzle_title.substr(code_index, 1)
		puzzle_code += str(counts[code_letter])


func _open_puzzle() -> void:
	puzzle_open = true
	puzzle_time = 0.0
	answer_input.text = ""
	puzzle_feedback_label.text = ""
	puzzle_title_label.text = "TITLE: " + puzzle_title
	passage_label.text = puzzle_passage
	puzzle_panel.visible = true
	prompt_label.visible = false
	player.call("set_controls_enabled", false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	answer_input.grab_focus()


func _close_puzzle() -> void:
	puzzle_open = false
	puzzle_panel.visible = false
	prompt_label.visible = true
	player.call("set_controls_enabled", true)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _submit_current_answer() -> void:
	_submit_answer(answer_input.text)


func _submit_answer(answer: String) -> void:
	if not puzzle_open:
		return
	if answer.length() != 4 or not answer.is_valid_int():
		puzzle_feedback_label.text = "Enter exactly four digits."
		return
	if answer != puzzle_code:
		puzzle_feedback_label.text = "That code is incorrect. Check your counts and try again."
		answer_input.select_all()
		return

	door_unlocked = true
	status_label.text = "Correct! The exit is unlocked. Return to it and press E to escape."
	var door_collision := door_area.get_node_or_null("DoorLeaf/DoorBlocker/CollisionShape3D") as CollisionShape3D
	if door_collision != null:
		door_collision.set_deferred("disabled", true)
	var door_leaf := door_area.get_node_or_null("DoorLeaf") as Node3D
	if door_leaf != null:
		create_tween().tween_property(door_leaf, "rotation:y", -PI * 0.5, 0.8)
	_close_puzzle()


func _is_near_exit() -> bool:
	return door_area != null and player.global_position.distance_to(door_area.global_position) <= interaction_distance


func _refresh_prompt() -> void:
	if puzzle_open or game_finished:
		prompt_label.visible = false
		return

	prompt_label.visible = true
	if not _is_near_exit():
		prompt_label.text = "Explore the room and find the locked exit."
	elif door_unlocked:
		prompt_label.text = "Press E to escape through the unlocked exit."
	else:
		prompt_label.text = "Press E to examine the locked exit."


func _update_hunter_state(delta: float) -> void:
	var state := int(hunter.get("current_state"))
	if state == HunterState.CHASING and not hunter_detected:
		_begin_escape_sequence()

	if not hunter_detected or selected_safe_zone == null:
		return

	if _is_body_fully_inside_zone(player, selected_safe_zone):
		if not player_reached_safe_zone:
			player_reached_safe_zone = true
			player.set_meta("is_safe", true)
			_set_player_visuals_visible(false)
			status_label.text = "Hidden. Stay inside the green zone until the Hunter moves on."
	elif player_reached_safe_zone:
		player_reached_safe_zone = false
		safe_zone_timer = 0.0
		player.set_meta("is_safe", false)
		_set_player_visuals_visible(true)
		status_label.text = "You left the safe zone! Keep hiding or run."

	if player_reached_safe_zone and state != HunterState.CHASING:
		safe_zone_timer += delta
		if safe_zone_timer >= safe_zone_wait_time:
			_end_escape_sequence()


func _begin_escape_sequence() -> void:
	hunter_detected = true
	player_reached_safe_zone = false
	safe_zone_timer = 0.0
	if puzzle_open:
		_close_puzzle()
	selected_safe_zone = _choose_safe_zone()
	if selected_safe_zone == null:
		push_error("No safe zone is available for Lily to guide the player.")
		return

	hunter.set("safe_zone", selected_safe_zone)
	guiding_player = true
	status_label.text = "The Hunter spotted you! Follow Lily to the highlighted safe zone."
	_show_lily_message("Oh! He's seen you! Quick, follow me!", 5.0)


func _choose_safe_zone() -> Area3D:
	var available_zones: Array[Area3D] = []
	for zone in safe_zones:
		if zone != null and not _is_body_fully_inside_zone(player, zone):
			available_zones.append(zone)
	if available_zones.is_empty():
		available_zones.assign(safe_zones)
	return available_zones.pick_random() if not available_zones.is_empty() else null


func _update_safe_zone_visuals() -> void:
	for zone in safe_zones:
		var visual := zone.get_node_or_null("SafeZoneVisual") as MeshInstance3D
		if visual == null:
			continue
		var material := visual.material_override as StandardMaterial3D
		if zone == selected_safe_zone:
			if player_reached_safe_zone:
				material.albedo_color = Color(0.1, 1.0, 0.2, 0.28)
			else:
				material.albedo_color = Color(1.0, 0.8, 0.15, 0.22)
		else:
			material.albedo_color = Color(0.2, 0.65, 1.0, 0.16)


func _set_player_visuals_visible(visible: bool) -> void:
	for node in player.find_children("*", "VisualInstance3D", true, false):
		var visual := node as VisualInstance3D
		visual.visible = visible


func _end_escape_sequence() -> void:
	hunter_detected = false
	guiding_player = false
	player_reached_safe_zone = false
	safe_zone_timer = 0.0
	player.set_meta("is_safe", false)
	_set_player_visuals_visible(true)
	hunter.set("safe_zone", null)
	selected_safe_zone = null
	status_label.text = "The Hunter has moved on. Keep solving the puzzle."
	if dialogue != null:
		dialogue.call("hide_message")


func _is_body_fully_inside_zone(body: CharacterBody3D, zone: Area3D) -> bool:
	var body_shape := body.get_node_or_null("CollisionShape3D") as CollisionShape3D
	var zone_shape := zone.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if body_shape == null or zone_shape == null or not zone_shape.shape is BoxShape3D:
		return zone.overlaps_body(body)

	var body_extents := Vector3.ZERO
	var body_basis := body_shape.global_transform.basis
	var shape := body_shape.shape
	if shape is CapsuleShape3D:
		var capsule_shape := shape as CapsuleShape3D
		var radius_scale := maxf(body_basis.x.length(), body_basis.z.length())
		body_extents.x = capsule_shape.radius * radius_scale
		body_extents.z = capsule_shape.radius * radius_scale
		body_extents.y = maxf(capsule_shape.height * body_basis.y.length() * 0.5, body_extents.x)
	elif shape is BoxShape3D:
		var box_shape := shape as BoxShape3D
		body_extents = box_shape.size * 0.5
	else:
		return zone.overlaps_body(body)

	var local_center := zone_shape.to_local(body_shape.global_position)
	var zone_box := zone_shape.shape as BoxShape3D
	var zone_extents := zone_box.size * 0.5
	var available_extents := zone_extents - body_extents
	return (
		available_extents.x >= 0.0
		and available_extents.y >= 0.0
		and available_extents.z >= 0.0
		and absf(local_center.x) <= available_extents.x
		and absf(local_center.y) <= available_extents.y
		and absf(local_center.z) <= available_extents.z
	)


func _update_lily() -> void:
	if is_talking and not guiding_player:
		_stop_lily()
		return

	if guiding_player and selected_safe_zone != null:
		if _xz_distance(lily.global_position, selected_safe_zone.global_position) <= 0.8:
			guiding_player = false
			_set_lily_state(LilyState.IDLE)
			if dialogue != null:
				dialogue.call("hide_message")
			return
		_set_lily_state(LilyState.RUN)
		navigation_agent.target_position = selected_safe_zone.global_position
		_move_lily_toward_target(3.2)
		return

	var follow_target := player.global_position - player.global_transform.basis.z * 1.4
	follow_target.y = lily.global_position.y
	var distance := _xz_distance(lily.global_position, follow_target)
	if distance <= 1.4:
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
	if puzzle_open and not is_talking and not hunter_detected:
		puzzle_time += delta
		if hint_count < PUZZLE_HINTS.size() and puzzle_time >= hint_delay:
			_show_lily_message(PUZZLE_HINTS[hint_count], 6.0)
			hint_count += 1
			puzzle_time = 0.0
		return

	if is_talking or hunter_detected or puzzle_open:
		return

	story_timer += delta
	if story_timer >= next_story_time:
		story_timer = 0.0
		next_story_time = randf_range(60.0, 100.0)
		_show_lily_message(LILY_STORIES.pick_random(), 6.0)


func _show_lily_message(message: String, duration: float) -> void:
	if is_talking:
		if dialogue != null:
			dialogue.call("hide_message")
	is_talking = true
	dialogue_timer = duration
	_set_lily_state(LilyState.FLOAT)
	if dialogue != null:
		dialogue.call("show_hint", message)


func _set_lily_state(state: int) -> void:
	if lily.has_method("change_state"):
		lily.call("change_state", state)


func _xz_distance(first: Vector3, second: Vector3) -> float:
	return Vector2(first.x - second.x, first.z - second.z).length()


func _process(delta: float) -> void:
	if not is_talking or game_finished:
		return
	dialogue_timer -= delta
	if dialogue_timer <= 0.0:
		is_talking = false
		if dialogue != null:
			dialogue.call("hide_message")


func _on_player_caught() -> void:
	var hunter_game_over := hunter.get_node_or_null("GameHUD/GameOverLabel") as Label
	if hunter_game_over != null:
		hunter_game_over.hide()
	_show_end_screen("GAME OVER", "The Hunter caught you. Try again and use Lily's safe zones.")


func _show_end_screen(title: String, message: String) -> void:
	game_finished = true
	puzzle_open = false
	puzzle_panel.visible = false
	prompt_label.visible = false
	player.call("set_controls_enabled", false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var contents := end_panel.get_child(0) as VBoxContainer
	(contents.get_node("EndTitle") as Label).text = title
	(contents.get_node("EndMessage") as Label).text = message
	end_panel.visible = true


func _restart_floor() -> void:
	get_tree().reload_current_scene()
