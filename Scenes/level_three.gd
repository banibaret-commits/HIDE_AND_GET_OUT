extends Node3D

# ==================================================
# LILY STATES
# ==================================================

enum LilyState {
	IDLE,
	WALK,
	RUN,
	FLOAT
}

# ==================================================
# REFERENCES
# ==================================================

@export_group("Characters")
@export var player: CharacterBody3D
@export var lily: CharacterBody3D
@export var hunter: CharacterBody3D

@export_group("Environment")
@export var floor_root: Node3D

@export_group("UI")
@export var dialogue: CanvasLayer

@export_group("Door")
@export var door: Node3D

# ==================================================
# LILY SETTINGS
# ==================================================

@export_group("Lily")
@export var interaction_distance: float = 2.5
@export var follow_distance: float = 1.4
@export var follow_speed: float = 1.8
@export var guide_speed: float = 2.8

# ==================================================
# STORY SETTINGS
# ==================================================

@export_group("Story")
@export var story_min_time: float = 15.0
@export var story_max_time: float = 25.0
@export var dialogue_duration: float = 6.0

# ==================================================
# HUNTER SETTINGS
# ==================================================

@export_group("Hunter Patrol")
@export var hunter_patrol_speed: float = 2.0
@export var patrol_point_count: int = 12
@export var hunter_min_wait_time: float = 1.0
@export var hunter_max_wait_time: float = 3.0

# ==================================================
# SAFE ZONE SETTINGS
# ==================================================

@export_group("Safe Zone")
@export var safe_zone_size: Vector3 = Vector3(4.0, 2.5, 4.0)
@export var safe_zone_height: float = 1.25
@export var safe_zone_green: Color = Color(0.1, 1.0, 0.15, 0.32)
@export var safe_zone_inactive: Color = Color(0.1, 0.35, 1.0, 0.18)
@export var safe_zone_emission_energy: float = 1.5
@export var safe_zone_relocation_delay: float = 2.0

var safe_zone: Area3D
var safe_zone_mesh: MeshInstance3D
var safe_zone_material: StandardMaterial3D
var safe_zone_shape: CollisionShape3D

var safe_zone_position: Vector3
var safe_zone_protected: bool = false
var safe_zone_relocation_timer: float = 0.0

# ==================================================
# DOOR SETTINGS
# ==================================================

@export_group("Door Code")
@export var door_interaction_distance: float = 3.0
@export var correct_code: String = "1913"
@export_file("*.tscn") var next_scene: String = "res://Scenes/escaped.tscn"

# ==================================================
# INTERNAL VARIABLES
# ==================================================

var navigation_agent: NavigationAgent3D
var hunter_navigation_agent: NavigationAgent3D

var hunter_patrol_points: Array[Marker3D] = []

var generated_nodes: Node3D
var navigation_region: NavigationRegion3D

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

var lily_guiding: bool = false
var lily_target_position: Vector3

# ==================================================
# PLANETARY HINTS
# ==================================================

const PLANETARY_HINTS: Array[String] = [
	"Mercury is the smallest planet, but its day lasts longer than its year.",
	"One planet rotates in the opposite direction to most planets. It is named after the Roman goddess of beauty.",
	"Only one known planet has liquid oceans on its surface and an atmosphere that supports life.",
	"Mars has a rusty appearance and is home to a volcano taller than any mountain on Earth.",
	"One giant planet has a storm that has lasted for centuries.",
	"Saturn's rings are made mostly of ice and rock, and the planet is less dense than water."
]

# ==================================================
# LILY STORIES
# ==================================================

const LILY_STORIES: Array[String] = [
	"Sometimes I wonder what the world looks like beyond these walls.",
	"I used to look at the stars and imagine that every planet held a different secret.",
	"People think the silence here is peaceful. It isn't.",
	"I remember looking up at the night sky. I always wondered what was waiting out there.",
	"Some secrets are hidden in places nobody thinks to look.",
	"Keep going. I have a feeling the answers are closer than you think."
]

# ==================================================
# READY
# ==================================================

func _ready() -> void:

	randomize()

	if player == null:
		player = get_node_or_null("Player") as CharacterBody3D

	if lily == null:
		lily = get_node_or_null("Ghost_Lily") as CharacterBody3D

	if hunter == null:
		hunter = get_node_or_null("Hunter") as CharacterBody3D

	if floor_root == null:
		floor_root = get_node_or_null("Floor_1") as Node3D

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

	if hunter == null:
		push_error("Level Three: Hunter reference is missing.")
		return

	if floor_root == null:
		push_error("Level Three: Floor_1 reference is missing.")
		return

	if dialogue == null:
		push_error("Level Three: GhostDialogue reference is missing.")
		return

	if door == null:
		push_error("Level Three: Door reference is missing.")
		return

	navigation_agent = lily.get_node_or_null(
		"NavigationAgent3D"
	) as NavigationAgent3D

	if navigation_agent == null:
		push_error("Lily needs a NavigationAgent3D child.")
		return

	generated_nodes = Node3D.new()
	generated_nodes.name = "GeneratedGameplay"
	add_child(generated_nodes)

	await get_tree().physics_frame

	navigation_region = _find_navigation_region(floor_root)

	if navigation_region == null:
		push_error("Floor_1 needs a NavigationRegion3D with a baked NavigationMesh.")
		return

	if navigation_region.navigation_mesh == null:
		push_error("Floor_1 NavigationRegion3D has no NavigationMesh.")
		return

	var navigation_map := navigation_region.get_navigation_map()

	while (
		navigation_map.is_valid()
		and NavigationServer3D.map_get_iteration_id(navigation_map) == 0
	):
		await get_tree().physics_frame

	if not navigation_map.is_valid():
		push_error("Level Three navigation map is not ready.")
		return

	_create_hunter_patrol_points()
	_create_random_safe_zone()
	await _setup_hunter()

	dialogue.call("hide_message")

	_create_door_prompt()
	_create_keypad()
	_schedule_next_story()


# ==================================================
# FIND NAVIGATION REGION
# ==================================================

func _find_navigation_region(root: Node) -> NavigationRegion3D:

	if root is NavigationRegion3D:
		return root as NavigationRegion3D

	for child in root.get_children():

		var result := _find_navigation_region(child)

		if result != null:
			return result

	return null


# ==================================================
# GET RANDOM NAVIGATION POSITION
# ==================================================

func _get_random_navigation_position() -> Vector3:

	if navigation_region == null:
		return Vector3.ZERO

	var nav_mesh := navigation_region.navigation_mesh

	if nav_mesh == null:
		return Vector3.ZERO

	var vertices := nav_mesh.get_vertices()

	if vertices.is_empty():
		return navigation_region.global_position

	var minimum := Vector3(INF, INF, INF)
	var maximum := Vector3(-INF, -INF, -INF)

	for vertex in vertices:

		var world_vertex := navigation_region.to_global(vertex)

		minimum.x = minf(minimum.x, world_vertex.x)
		minimum.z = minf(minimum.z, world_vertex.z)

		maximum.x = maxf(maximum.x, world_vertex.x)
		maximum.z = maxf(maximum.z, world_vertex.z)

	var navigation_map := navigation_region.get_navigation_map()

	for attempt in range(40):

		var candidate := Vector3(
			randf_range(minimum.x, maximum.x),
			navigation_region.global_position.y,
			randf_range(minimum.z, maximum.z)
		)

		var closest := NavigationServer3D.map_get_closest_point(
			navigation_map,
			candidate
		)

		if closest.distance_to(candidate) < 1.5:
			return closest

	# FIX: PackedVector3Array has no pick_random().
	# Select a random vertex using its index instead.
	var random_index: int = randi_range(0, vertices.size() - 1)

	var selected_vertex: Vector3 = vertices[random_index]

	return navigation_region.to_global(selected_vertex)


# ==================================================
# CREATE HUNTER PATROL POINTS
# ==================================================

func _create_hunter_patrol_points() -> void:

	hunter_patrol_points.clear()

	var points_container := Node3D.new()
	points_container.name = "HunterPatrolPoints"
	generated_nodes.add_child(points_container)

	for index in range(patrol_point_count):

		var point := Marker3D.new()
		point.name = "PatrolPoint_%02d" % index

		var point_position := _get_random_navigation_position()

		points_container.add_child(point)
		point.global_position = point_position

		hunter_patrol_points.append(point)

	print("Hunter patrol points created: ", hunter_patrol_points.size())


# ==================================================
# RANDOM SAFE ZONE
# ==================================================

func _create_random_safe_zone() -> void:

	safe_zone = Area3D.new()
	safe_zone.name = "RandomSafeZone"

	safe_zone.monitoring = true
	safe_zone.monitorable = true

	safe_zone.collision_layer = 0
	safe_zone.collision_mask = player.collision_layer

	generated_nodes.add_child(safe_zone)

	safe_zone_shape = CollisionShape3D.new()
	safe_zone_shape.name = "SafeZoneCollision"

	var box := BoxShape3D.new()
	box.size = safe_zone_size
	safe_zone_shape.shape = box
	safe_zone.add_child(safe_zone_shape)

	safe_zone_mesh = MeshInstance3D.new()
	safe_zone_mesh.name = "SafeZoneVisual"
	var box_mesh := BoxMesh.new()
	box_mesh.size = safe_zone_size
	safe_zone_mesh.mesh = box_mesh

	safe_zone_material = StandardMaterial3D.new()
	safe_zone_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	safe_zone_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	safe_zone_material.albedo_color = safe_zone_inactive
	safe_zone_material.emission_enabled = true
	safe_zone_material.emission = safe_zone_inactive
	safe_zone_material.emission_energy_multiplier = safe_zone_emission_energy
	safe_zone_mesh.material_override = safe_zone_material
	safe_zone.add_child(safe_zone_mesh)

	_move_safe_zone_to_random_position()
	_set_safe_zone_color(false)


func _move_safe_zone_to_random_position() -> void:
	if safe_zone == null:
		return
	safe_zone_position = _get_random_navigation_position()
	safe_zone.global_position = safe_zone_position + Vector3.UP * safe_zone_height
	print("New safe zone position: ", safe_zone_position)


func _set_safe_zone_color(protected: bool) -> void:
	if safe_zone_material == null:
		return
	var selected_color := safe_zone_green if protected else safe_zone_inactive
	safe_zone_material.albedo_color = selected_color
	safe_zone_material.emission = selected_color


# ==================================================
# WHOLE BODY SAFE ZONE CHECK
# ==================================================

func _is_character_fully_inside_safe_zone(
	character: CharacterBody3D
) -> bool:
	if character == null or safe_zone_shape == null:
		return false
	var body_shape := character.get_node_or_null(
		"CollisionShape3D"
	) as CollisionShape3D
	if body_shape == null or body_shape.shape == null:
		return false

	var body_extents := Vector3.ZERO
	var body_basis := body_shape.global_transform.basis
	if body_shape.shape is CapsuleShape3D:
		var capsule := body_shape.shape as CapsuleShape3D
		var radius_scale := maxf(
			body_basis.x.length(),
			body_basis.z.length()
		)
		body_extents.x = capsule.radius * radius_scale
		body_extents.z = capsule.radius * radius_scale
		body_extents.y = maxf(
			capsule.height * body_basis.y.length() * 0.5,
			body_extents.x
		)
	elif body_shape.shape is BoxShape3D:
		var body_box := body_shape.shape as BoxShape3D
		body_extents = body_box.size * 0.5
	else:
		return false

	var local_center := safe_zone_shape.to_local(
		body_shape.global_position
	)
	var safe_box := safe_zone_shape.shape as BoxShape3D
	var safe_extents := safe_box.size * 0.5
	return (
		absf(local_center.x) + body_extents.x <= safe_extents.x
		and absf(local_center.y) + body_extents.y <= safe_extents.y
		and absf(local_center.z) + body_extents.z <= safe_extents.z
	)


# ==================================================
# SAFE ZONE PROTECTION
# ==================================================

func _update_safe_zone(delta: float) -> void:
	if player == null or lily == null:
		return

	var player_inside := _is_character_fully_inside_safe_zone(player)
	var lily_inside := _is_character_fully_inside_safe_zone(lily)
	var both_inside := player_inside and lily_inside

	if both_inside:
		if not safe_zone_protected:
			safe_zone_protected = true
			_set_safe_zone_color(true)
			hunter.set("enable_safe_zone", true)
			print("Safe zone activated. Player and Lily are protected.")
		return

	if safe_zone_protected:
		safe_zone_protected = false
		_set_safe_zone_color(false)
		hunter.set("enable_safe_zone", false)
		safe_zone_relocation_timer = safe_zone_relocation_delay

	if safe_zone_relocation_timer > 0.0:
		safe_zone_relocation_timer -= delta
		if safe_zone_relocation_timer <= 0.0:
			_move_safe_zone_to_random_position()
			print("Safe zone relocated.")


# ==================================================
# HUNTER INITIALIZATION
# ==================================================

func _setup_hunter() -> void:
	if hunter == null:
		return
	if not hunter.is_node_ready():
		await hunter.ready

	hunter_navigation_agent = hunter.get_node_or_null(
		"NavigationAgent3D"
	) as NavigationAgent3D
	if hunter_navigation_agent == null:
		push_error("Hunter needs a NavigationAgent3D child.")
		return

	if not hunter.has_method("configure_for_game"):
		push_error("Hunter script needs configure_for_game().")
		return

	hunter.set("waypoints", hunter_patrol_points)
	hunter.call(
		"configure_for_game",
		player,
		safe_zone,
		hunter_patrol_points
	)
	hunter.set("walk_speed", hunter_patrol_speed)
	hunter.set("chase_speed", 5.0)
	hunter.set("wait_time", randf_range(hunter_min_wait_time, hunter_max_wait_time))
	hunter.set("enable_player_detection", true)
	hunter.set("enable_attack", true)
	hunter.set("enable_safe_zone", false)

	await get_tree().physics_frame
	if hunter.has_method("start_hunt"):
		hunter.call("start_hunt")


# ==================================================
# PHYSICS PROCESS
# ==================================================

func _physics_process(delta: float) -> void:
	if player == null or lily == null or game_finished:
		return

	_update_safe_zone(delta)
	_update_lily()


# ==================================================
# PROCESS
# ==================================================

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


# ==================================================
# INPUT
# ==================================================

func _input(event: InputEvent) -> void:
	if game_finished:
		return

	if keypad_open:
		var cancel_pressed := event.is_action_pressed("ui_cancel")
		if event is InputEventKey:
			if event.pressed and not event.echo:
				cancel_pressed = cancel_pressed or event.keycode == KEY_ESCAPE
		if cancel_pressed:
			_close_keypad()
			get_viewport().set_input_as_handled()
		return

	var interact_pressed := event.is_action_pressed("interact")
	if event is InputEventKey:
		if event.pressed and not event.echo:
			if event.keycode == KEY_E or event.physical_keycode == KEY_E:
				interact_pressed = true
	if not interact_pressed:
		return

	if _is_near_door():
		_open_keypad()
		get_viewport().set_input_as_handled()
		return

	if _is_near_lily():
		_give_random_hint()
		get_viewport().set_input_as_handled()


# ==================================================
# LILY MOVEMENT AND GUIDANCE
# ==================================================

func _update_lily() -> void:
	if navigation_agent == null:
		return

	if is_talking or keypad_open:
		_stop_lily()
		_set_lily_state(LilyState.FLOAT)
		return

	var hunter_is_chasing := false
	if hunter != null:
		hunter_is_chasing = int(hunter.get("current_state")) == 2

	if hunter_is_chasing and not safe_zone_protected:
		lily_guiding = true
		lily_target_position = safe_zone_position
		var distance_to_zone := _xz_distance(
			lily.global_position,
			lily_target_position
		)
		if distance_to_zone > 1.0:
			_set_lily_state(LilyState.RUN)
			navigation_agent.target_position = lily_target_position
			_move_lily_toward_target(guide_speed)
		else:
			_stop_lily()
			_set_lily_state(LilyState.IDLE)
		return

	lily_guiding = false
	var follow_target := player.global_position - (
		player.global_transform.basis.z * follow_distance
	)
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


# ==================================================
# LILY INTERACTION
# ==================================================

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


# ==================================================
# AUTOMATIC LILY STORIES
# ==================================================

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


# ==================================================
# LILY DIALOGUE
# ==================================================

func _show_lily_message(message: String, duration: float) -> void:
	if is_talking:
		return
	is_talking = true
	dialogue_timer = duration
	_set_lily_state(LilyState.FLOAT)
	if dialogue != null:
		dialogue.call("show_hint", message)


# ==================================================
# DOOR DISTANCE
# ==================================================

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


# ==================================================
# DOOR PROMPT
# ==================================================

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


# ==================================================
# CREATE KEYPAD
# ==================================================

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


# ==================================================
# OPEN KEYPAD
# ==================================================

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


# ==================================================
# CLOSE KEYPAD
# ==================================================

func _close_keypad() -> void:
	keypad_open = false
	keypad_layer.hide()
	if is_talking:
		_set_lily_state(LilyState.FLOAT)
	else:
		_set_lily_state(LilyState.IDLE)


# ==================================================
# CODE VALIDATION
# ==================================================

func _on_code_submitted(_submitted_text: String) -> void:
	_submit_code()


func _submit_code() -> void:
	if not keypad_open or game_finished:
		return

	var entered_code := code_input.text.strip_edges()
	if entered_code == correct_code:
		keypad_message.text = "ACCESS GRANTED"
		game_finished = true
		if hunter != null and hunter.has_method("stop_hunt"):
			hunter.call("stop_hunt")
		var result := get_tree().change_scene_to_file(next_scene)
		if result != OK:
			game_finished = false
			keypad_message.text = "Could not load the next scene."
			push_error("Could not load scene: " + next_scene)
	else:
		keypad_message.text = "INCORRECT CODE. TRY AGAIN."
		code_input.text = ""
		code_input.grab_focus()
