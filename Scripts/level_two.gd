
extends Node3D

const LEVEL_THREE_SCENE := "res://Scenes/level_three.tscn"
const EXIT_CODE := "4196"

const HUNTER_WARNING_DISTANCE := 18.0
const HUNTER_WARNING_RESET_DISTANCE := 20.0
const HUNTER_WARNING_REPEAT_SECONDS := 7.0

const AMBIENT_MUSIC := preload(
	"res://Assets/Horror SFX Volume 1 - Drones 1 OGG/Horror Pack 1/Drones/horror_01_drone_05.ogg"
)

const WARNING_MUSIC := preload(
	"res://Assets/Horror SFX Volume 1 - Drones 1 OGG/Horror Pack 1/Drones/horror_01_drone_05.ogg"
)

@export_group("Hunter Reference")
@export var hunter_path: NodePath = ^"Hunter2/AuxScene"

@onready var player: CharacterBody3D = get_node_or_null("Player") as CharacterBody3D
@onready var lily: CharacterBody3D = get_node_or_null("Ghost_Lily") as CharacterBody3D
@onready var navigation_agent: NavigationAgent3D = get_node_or_null(
	"Ghost_Lily/NavigationAgent3D"
) as NavigationAgent3D

@onready var door_leaf: MeshInstance3D = get_node_or_null(
	"ExitDoor/DoorLeaf"
) as MeshInstance3D

@onready var door_blocker: CollisionShape3D = get_node_or_null(
	"ExitDoor/Body/CollisionShape3D"
) as CollisionShape3D

var hunter: Node3D

var safe_zones: Array[Area3D] = []
var selected_safe_zone: Area3D

var was_chasing := false
var hunter_was_near := false
var hunter_warning_cooldown := 0.0

var puzzle_open := false
var level_complete := false

var hint_count := 0
var dialogue_timer := 0.0
var fps_timer := 0.0

var low_fps_samples := 0
var high_fps_samples := 0

var is_talking := false
var safe_zone_displayed_hidden := false
var navigation_ready := false

var ambient_player: AudioStreamPlayer
var warning_player: AudioStreamPlayer

var hud: CanvasLayer
var status_label: Label
var hunter_indicator_label: Label
var prompt_label: Label
var dialogue_label: Label
var instructions_label: Label
var fps_label: Label

var puzzle_panel: PanelContainer
var answer_input: LineEdit
var feedback_label: Label
var hint_button: Button
var completion_label: Label

const HINTS: Array[String] = [
	"Read the four phrases in order; each gives one digit.",
	"Count the hooks, mirror, cuts, then knots.",
	"The exit code is 4196."
]


# ---------------------------------------------------------
# INITIALIZATION
# ---------------------------------------------------------

func _ready() -> void:
	_build_hud()

	_start_music(
		AMBIENT_MUSIC,
		-19.0,
		"LevelTwoAmbient"
	)

	# Resolve the Hunter BEFORE using it anywhere.
	hunter = _resolve_hunter()

	if player == null:
		push_error("Level Two: Player node was not found at Player.")
		return

	if lily == null:
		push_error("Level Two: Ghost_Lily node was not found.")
		return

	if navigation_agent == null:
		push_error("Level Two: Lily's NavigationAgent3D was not found.")

	if door_leaf == null:
		push_error("Level Two: ExitDoor/DoorLeaf was not found.")

	if door_blocker == null:
		push_error("Level Two: ExitDoor/Body/CollisionShape3D was not found.")

	if hunter == null:
		push_error(
			"Level Two: Hunter controller was not found. "
			+ "Check Hunter2/AuxScene and the Hunter script."
		)
	else:
		print("Level Two Hunter found: ", hunter.get_path())

		if not hunter.has_method("configure_for_game"):
			push_error(
				"Level Two: The resolved Hunter node does not have "
				+ "configure_for_game(). Check which node has hunter.gd attached."
			)
			hunter = null

	# Find safe zones.
	safe_zones.clear()

	for node in get_tree().get_nodes_in_group("safe_zones"):
		if node is Area3D and is_ancestor_of(node):
			safe_zones.append(node as Area3D)

	# Select the closest safe zone.
	if safe_zones.is_empty():
		push_error("Level Two requires at least one safe zone.")
	else:
		selected_safe_zone = _find_closest_safe_zone()

		_set_safe_zone_materials(false)

		_set_hunter_safe_zone()

	# Create Hunter warning audio.
	warning_player = AudioStreamPlayer.new()
	warning_player.name = "HunterWarning"
	warning_player.volume_db = -10.0
	warning_player.stream = WARNING_MUSIC

	if warning_player.stream is AudioStreamOggVorbis:
		(warning_player.stream as AudioStreamOggVorbis).loop = true

	add_child(warning_player)

	# Initialize player controls.
	if player.has_method("set_controls_enabled"):
		player.call("set_controls_enabled", true)
	else:
		push_warning("Player does not have set_controls_enabled().")

	player.add_to_group("players")

	if not player.is_connected(
		"interact_requested",
		_on_player_interact_requested
	):
		if player.has_signal("interact_requested"):
			player.connect(
				"interact_requested",
				_on_player_interact_requested
			)
		else:
			push_warning("Player does not have interact_requested signal.")

	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	# Wait for the navigation map to become available.
	if navigation_agent != null:
		await get_tree().physics_frame

		var navigation_map := navigation_agent.get_navigation_map()

		while (
			is_inside_tree()
			and navigation_map.is_valid()
			and NavigationServer3D.map_get_iteration_id(navigation_map) == 0
		):
			await get_tree().physics_frame

		navigation_ready = navigation_map.is_valid()

		if not navigation_ready:
			push_error(
				"Level Two: Lily's navigation map is not ready."
			)
	else:
		navigation_ready = false

	# Collect Hunter patrol waypoints.
	var patrol_points: Array[Marker3D] = []

	var waypoints_node := get_node_or_null("Waypoints")

	if waypoints_node != null:
		for waypoint in waypoints_node.get_children():
			if waypoint is Marker3D:
				patrol_points.append(waypoint as Marker3D)
	else:
		push_warning("Level Two: Waypoints node was not found.")

	# Configure Hunter.
	if hunter != null:
		if navigation_ready:
			hunter.call(
				"configure_for_game",
				player,
				selected_safe_zone,
				patrol_points
			)

			_set_hunter_safe_zone()

			print(
				"Level Two Hunter configured. Patrol points: ",
				patrol_points.size()
			)
		else:
			push_warning(
				"Hunter was found but Lily's navigation map is not ready. "
				+ "Hunter configuration was skipped."
			)

	status_label.text = (
		"Follow the four-line clue beside the entrance door, "
		+ "then enter its digits at the exit."
	)

	_refresh_prompt()


func _find_closest_safe_zone() -> Area3D:
	if safe_zones.is_empty() or player == null:
		return null

	var closest_zone: Area3D = safe_zones[0]

	var closest_distance := player.global_position.distance_squared_to(
		closest_zone.global_position
	)

	for zone in safe_zones:
		var distance := player.global_position.distance_squared_to(
			zone.global_position
		)

		if distance < closest_distance:
			closest_zone = zone
			closest_distance = distance

	return closest_zone


# ---------------------------------------------------------
# HUNTER RESOLUTION AND VALIDATION
# ---------------------------------------------------------

func _resolve_hunter() -> Node3D:
	# First try the exported path.
	var found := get_node_or_null(hunter_path) as Node3D

	if found != null and found.has_method("configure_for_game"):
		return found

	# Try the Hunter2 root.
	found = get_node_or_null("Hunter2") as Node3D

	if found != null and found.has_method("configure_for_game"):
		return found

	# Try a direct Hunter node.
	found = get_node_or_null("Hunter") as Node3D

	if found != null and found.has_method("configure_for_game"):
		return found

	# Search all descendants for the node with hunter.gd attached.
	return _find_hunter_controller(self)


func _find_hunter_controller(root: Node) -> Node3D:
	for child in root.get_children():
		if child is Node3D:
			var spatial_child := child as Node3D

			if spatial_child.has_method("configure_for_game"):
				return spatial_child

		var result := _find_hunter_controller(child)

		if result != null:
			return result

	return null


func _hunter_has_property(property_name: String) -> bool:
	if hunter == null or not is_instance_valid(hunter):
		return false

	for property_info in hunter.get_property_list():
		if str(property_info.get("name", "")) == property_name:
			return true

	return false


func _hunter_is_hunting() -> bool:
	if not _hunter_has_property("current_state"):
		return false

	return int(hunter.get("current_state")) == 2


func _hunter_has_started() -> bool:
	if not _hunter_has_property("hunt_started"):
		return false

	return bool(hunter.get("hunt_started"))


func _hunter_player_is_hidden() -> bool:
	if hunter == null or not is_instance_valid(hunter):
		return false

	if not hunter.has_method("is_player_in_safe_zone"):
		return false

	return bool(hunter.call("is_player_in_safe_zone"))


func _set_hunter_safe_zone() -> void:
	if hunter == null or not is_instance_valid(hunter):
		return

	if selected_safe_zone == null:
		return

	if _hunter_has_property("safe_zone"):
		hunter.set("safe_zone", selected_safe_zone)


# ---------------------------------------------------------
# PROCESS
# ---------------------------------------------------------

func _process(delta: float) -> void:
	fps_timer += delta

	if fps_timer >= 0.5:
		fps_timer = 0.0

		var current_fps := Engine.get_frames_per_second()
		var viewport := get_viewport()

		if current_fps < 30:
			low_fps_samples += 1
			high_fps_samples = 0

			if low_fps_samples >= 3 and viewport.scaling_3d_scale > 0.55:
				viewport.scaling_3d_scale = maxf(
					0.55,
					viewport.scaling_3d_scale - 0.1
				)

				low_fps_samples = 0

		elif current_fps > 45:
			high_fps_samples += 1
			low_fps_samples = 0

			if high_fps_samples >= 6 and viewport.scaling_3d_scale < 0.85:
				viewport.scaling_3d_scale = minf(
					0.85,
					viewport.scaling_3d_scale + 0.05
				)

				high_fps_samples = 0

		else:
			low_fps_samples = 0
			high_fps_samples = 0

		fps_label.text = "FPS: %d | 3D: %d%%" % [
			current_fps,
			roundi(viewport.scaling_3d_scale * 100.0)
		]

		fps_label.add_theme_color_override(
			"font_color",
			Color(0.5, 1.0, 0.62)
			if current_fps >= 30
			else Color(1.0, 0.62, 0.35)
		)

	if is_talking:
		dialogue_timer -= delta

		if dialogue_timer <= 0.0:
			is_talking = false
			dialogue_label.hide()

	_update_hunter_indicator()


func _physics_process(delta: float) -> void:
	if level_complete:
		return

	hunter_warning_cooldown = maxf(
		0.0,
		hunter_warning_cooldown - delta
	)

	_update_hunter_state()
	_update_lily()
	_update_safe_zone_state()
	_refresh_prompt()


# ---------------------------------------------------------
# INPUT
# ---------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return

	if puzzle_open:
		_close_puzzle()
	elif player != null and player.has_method("toggle_pause_menu"):
		player.call("toggle_pause_menu")

	get_viewport().set_input_as_handled()


func _on_player_interact_requested() -> void:
	if level_complete or puzzle_open:
		return

	if _is_near_exit():
		_open_puzzle()
	else:
		status_label.text = "Get close to the exit door to enter the code."


# ---------------------------------------------------------
# HUD
# ---------------------------------------------------------

func _build_hud() -> void:
	hud = CanvasLayer.new()
	hud.name = "LevelTwoHUD"
	add_child(hud)

	status_label = Label.new()
	status_label.position = Vector2(24, 132)
	status_label.size = Vector2(1000, 40)
	status_label.add_theme_font_size_override("font_size", 18)
	status_label.add_theme_color_override("font_color", Color.WHITE)
	hud.add_child(status_label)

	hunter_indicator_label = Label.new()
	hunter_indicator_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	hunter_indicator_label.position = Vector2(-350, 210)
	hunter_indicator_label.size = Vector2(700, 36)
	hunter_indicator_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hunter_indicator_label.add_theme_font_size_override("font_size", 20)
	hunter_indicator_label.add_theme_color_override(
		"font_color",
		Color(1.0, 0.35, 0.25)
	)
	hunter_indicator_label.add_theme_color_override(
		"font_shadow_color",
		Color(0.0, 0.0, 0.0, 0.95)
	)
	hunter_indicator_label.add_theme_constant_override("shadow_offset_x", 2)
	hunter_indicator_label.add_theme_constant_override("shadow_offset_y", 2)
	hunter_indicator_label.hide()
	hud.add_child(hunter_indicator_label)

	instructions_label = Label.new()
	instructions_label.text = (
		"OBJECTIVE\n"
		+ "1. Read the four-line clue beside the entrance door from top to bottom.\n"
		+ "2. Count the hooks, mirror, cuts, then knots; enter those four counts at the exit.\n"
		+ "3. The Hunter starts outside and enters after 8 seconds. Follow the HUNTER marker; hide in the green zone if Lily warns you."
	)
	instructions_label.position = Vector2(24, 18)
	instructions_label.size = Vector2(1080, 106)
	instructions_label.add_theme_font_size_override("font_size", 16)
	instructions_label.add_theme_color_override(
		"font_color",
		Color(0.91, 0.95, 1.0)
	)
	instructions_label.add_theme_color_override(
		"font_shadow_color",
		Color(0.015, 0.025, 0.05, 0.9)
	)
	instructions_label.add_theme_constant_override("shadow_offset_x", 1)
	instructions_label.add_theme_constant_override("shadow_offset_y", 1)
	hud.add_child(instructions_label)

	var controls := Label.new()
	controls.text = (
		"WASD / Arrows: move   Mouse: look   Space: jump   "
		+ "E: interact   Hold R: look behind   Click: capture mouse   Esc: pause menu"
	)
	controls.position = Vector2(24, 176)
	controls.size = Vector2(1200, 30)
	controls.add_theme_font_size_override("font_size", 16)
	controls.add_theme_color_override("font_color", Color.WHITE)
	hud.add_child(controls)

	fps_label = Label.new()
	fps_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	fps_label.position = Vector2(-250, 18)
	fps_label.size = Vector2(226, 28)
	fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	fps_label.add_theme_font_size_override("font_size", 18)
	fps_label.add_theme_color_override(
		"font_color",
		Color(0.5, 1.0, 0.62)
	)
	hud.add_child(fps_label)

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
	dialogue_label.position = Vector2(-500, -140)
	dialogue_label.size = Vector2(1000, 54)
	dialogue_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dialogue_label.add_theme_font_size_override("font_size", 20)
	dialogue_label.add_theme_color_override(
		"font_color",
		Color(0.78, 0.92, 1.0)
	)
	dialogue_label.hide()
	hud.add_child(dialogue_label)

	# Exit puzzle.
	puzzle_panel = PanelContainer.new()
	puzzle_panel.set_anchors_preset(Control.PRESET_CENTER)
	puzzle_panel.position = Vector2(-320, -190)
	puzzle_panel.size = Vector2(640, 380)
	puzzle_panel.hide()
	hud.add_child(puzzle_panel)

	var contents := VBoxContainer.new()
	contents.add_theme_constant_override("separation", 14)
	contents.add_theme_constant_override("margin_left", 24)
	contents.add_theme_constant_override("margin_right", 24)
	contents.add_theme_constant_override("margin_top", 20)
	contents.add_theme_constant_override("margin_bottom", 20)
	puzzle_panel.add_child(contents)

	var heading := Label.new()
	heading.text = "THE SECOND-FLOOR EXIT"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 26)
	contents.add_child(heading)

	var instructions := Label.new()
	instructions.text = (
		"Read the four lines in order. Count the hooks, mirror, cuts, then knots; "
		+ "enter those four numbers in that order."
	)
	instructions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	instructions.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	contents.add_child(instructions)

	answer_input = LineEdit.new()
	answer_input.placeholder_text = "Four-digit code"
	answer_input.max_length = 4
	answer_input.alignment = HORIZONTAL_ALIGNMENT_CENTER
	answer_input.add_theme_font_size_override("font_size", 22)
	answer_input.text_submitted.connect(_submit_answer)
	contents.add_child(answer_input)

	feedback_label = Label.new()
	feedback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	contents.add_child(feedback_label)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	contents.add_child(buttons)

	var unlock_button := Button.new()
	unlock_button.text = "Unlock"
	unlock_button.pressed.connect(_submit_current_answer)
	buttons.add_child(unlock_button)

	hint_button = Button.new()
	hint_button.pressed.connect(_give_hint)
	buttons.add_child(hint_button)
	_update_hint_button()

	var close_button := Button.new()
	close_button.text = "Close"
	close_button.pressed.connect(_close_puzzle)
	buttons.add_child(close_button)

	completion_label = Label.new()
	completion_label.set_anchors_preset(Control.PRESET_CENTER)
	completion_label.position = Vector2(-340, -80)
	completion_label.size = Vector2(680, 160)
	completion_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	completion_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	completion_label.add_theme_font_size_override("font_size", 36)
	completion_label.add_theme_color_override(
		"font_color",
		Color(0.75, 1.0, 0.8)
	)
	completion_label.text = "YOU ESCAPED\nThe second-floor exit is open."
	completion_label.hide()
	hud.add_child(completion_label)


# ---------------------------------------------------------
# AUDIO
# ---------------------------------------------------------

func _start_music(
	stream: AudioStream,
	volume: float,
	player_name: String
) -> void:
	ambient_player = AudioStreamPlayer.new()
	ambient_player.name = player_name
	ambient_player.stream = stream
	ambient_player.volume_db = volume
	add_child(ambient_player)

	if ambient_player.stream is AudioStreamOggVorbis:
		var ogg_stream := ambient_player.stream as AudioStreamOggVorbis
		ogg_stream.loop = true

	ambient_player.play()


# ---------------------------------------------------------
# HUNTER BEHAVIOR
# ---------------------------------------------------------

func _update_hunter_state() -> void:
	if hunter == null or not is_instance_valid(hunter):
		return

	var hunting := _hunter_is_hunting()
	var player_hidden := _hunter_player_is_hidden()

	var warning_distance := (
		HUNTER_WARNING_RESET_DISTANCE
		if hunter_was_near
		else HUNTER_WARNING_DISTANCE
	)

	var hunter_near := (
		_hunter_has_started()
		and not player_hidden
		and player.global_position.distance_to(hunter.global_position)
			<= warning_distance
	)

	if hunting and not was_chasing:
		if warning_player != null:
			warning_player.play()

		_show_lily_message(
			"The hunter sees you! Follow me to the marked hiding place.",
			5.0
		)

		status_label.text = (
			"HIDE! Reach the glowing safe zone before the hunter catches you."
		)

		hunter_warning_cooldown = HUNTER_WARNING_REPEAT_SECONDS

	elif not hunting and was_chasing:
		if warning_player != null:
			warning_player.stop()

		if player_hidden:
			status_label.text = "Safe! The hunter cannot see you here."
		else:
			status_label.text = (
				"The hunter has lost you. Find the clue and unlock the exit."
			)

	elif not hunting and hunter_near and not hunter_was_near:
		if warning_player != null:
			warning_player.play()

		_show_lily_message(
			"The hunter is close! Run to the glowing green safe zone now.",
			5.0
		)

		status_label.text = (
			"Lily warns the hunter is nearby! Run to the green safe zone."
		)

		hunter_warning_cooldown = HUNTER_WARNING_REPEAT_SECONDS

	elif not hunting and not hunter_near and hunter_was_near:
		if warning_player != null:
			warning_player.stop()

		if player_hidden:
			status_label.text = "Safe! The hunter cannot see you here."
		else:
			status_label.text = (
				"The hunter has moved away. Continue solving the clue."
			)

	elif (
		(hunting or hunter_near)
		and not player_hidden
		and hunter_warning_cooldown <= 0.0
	):
		if warning_player != null:
			warning_player.play()

		_show_lily_message(
			"Keep moving! The hunter is still nearby; run to the green safe zone.",
			5.0
		)

		status_label.text = (
			"The hunter is still nearby. Keep running to the green safe zone."
		)

		hunter_warning_cooldown = HUNTER_WARNING_REPEAT_SECONDS

	if not hunting and not hunter_near:
		hunter_warning_cooldown = 0.0

	hunter_was_near = hunter_near
	was_chasing = hunting

	_set_hunter_safe_zone()


# ---------------------------------------------------------
# SAFE ZONES
# ---------------------------------------------------------

func _update_safe_zone_state() -> void:
	if selected_safe_zone == null:
		return

	var player_hidden := _hunter_player_is_hidden()

	if player_hidden != safe_zone_displayed_hidden:
		safe_zone_displayed_hidden = player_hidden
		_set_safe_zone_materials(player_hidden)

	if player_hidden and was_chasing:
		status_label.text = "Safe! The hunter cannot see you here."

		if warning_player != null and warning_player.playing:
			warning_player.stop()


func _set_safe_zone_materials(player_hidden: bool) -> void:
	safe_zone_displayed_hidden = player_hidden

	for zone in safe_zones:
		var marker := zone.get_node_or_null(
			"SafeZoneFloor"
		) as MeshInstance3D

		if marker == null:
			continue

		var is_active_zone := zone == selected_safe_zone
		var material := StandardMaterial3D.new()

		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

		if is_active_zone:
			material.albedo_color = Color(0.12, 0.95, 0.32, 0.55)
			material.emission = Color(0.05, 0.7, 0.1)
		else:
			material.albedo_color = Color(0.55, 0.08, 0.08, 0.45)
			material.emission = Color(0.22, 0.01, 0.01)

		material.emission_enabled = true
		material.emission_energy_multiplier = 1.4
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

		marker.material_override = material


# ---------------------------------------------------------
# LILY FOLLOWING AND GUIDANCE
# ---------------------------------------------------------

func _update_lily() -> void:
	if lily == null or player == null:
		return

	if not navigation_ready or navigation_agent == null or is_talking:
		_stop_lily()
		return

	lily.global_position.y = player.global_position.y

	var follow_target := (
		player.global_position
		+ player.global_transform.basis.x.normalized() * 1.2
		- player.global_transform.basis.z.normalized() * 1.8
	)

	follow_target.y = lily.global_position.y

	var hunting := _hunter_is_hunting()

	if hunting and selected_safe_zone != null:
		follow_target = selected_safe_zone.global_position
		follow_target.y = lily.global_position.y

	if _xz_distance(lily.global_position, follow_target) <= 1.3:
		_stop_lily()

		if lily.has_method("change_state"):
			lily.call("change_state", 0)

		return

	navigation_agent.target_position = follow_target

	var next_position := navigation_agent.get_next_path_position()
	var direction := next_position - lily.global_position

	direction.y = 0.0

	if direction.length() <= 0.05:
		_stop_lily()
		return

	direction = direction.normalized()

	var lily_speed := 2.2 if hunting else 1.8

	lily.velocity.x = direction.x * lily_speed
	lily.velocity.z = direction.z * lily_speed

	lily.look_at(
		lily.global_position - direction,
		Vector3.UP
	)

	lily.move_and_slide()

	if lily.has_method("change_state"):
		lily.call(
			"change_state",
			2 if hunting else 1
		)


func _stop_lily() -> void:
	if lily == null:
		return

	lily.velocity = Vector3.ZERO
	lily.move_and_slide()


func _show_lily_message(message: String, duration: float) -> void:
	is_talking = true
	dialogue_timer = duration

	dialogue_label.text = "Lily: " + message
	dialogue_label.show()

	if lily != null and lily.has_method("change_state"):
		lily.call("change_state", 3)


# ---------------------------------------------------------
# EXIT PUZZLE
# ---------------------------------------------------------

func _open_puzzle() -> void:
	if player == null:
		return

	puzzle_open = true

	answer_input.text = ""
	feedback_label.text = ""

	puzzle_panel.show()
	prompt_label.hide()

	if player.has_method("set_controls_enabled"):
		player.call("set_controls_enabled", false)

	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	answer_input.grab_focus()


func _close_puzzle() -> void:
	puzzle_open = false
	puzzle_panel.hide()

	if player != null and player.has_method("set_controls_enabled"):
		player.call("set_controls_enabled", true)

	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _submit_current_answer() -> void:
	_submit_answer(answer_input.text)


func _submit_answer(answer: String) -> void:
	if not puzzle_open or level_complete:
		return

	if answer.length() != EXIT_CODE.length() or not answer.is_valid_int():
		feedback_label.text = "Enter exactly four digits."
		return

	if answer != EXIT_CODE:
		feedback_label.text = (
			"Incorrect. Read the clue from top to bottom."
		)

		answer_input.select_all()
		return

	if door_leaf == null or door_blocker == null:
		feedback_label.text = "The exit door is not configured correctly."
		push_error("Level Two: Exit door nodes are missing.")
		return

	level_complete = true
	puzzle_open = false

	puzzle_panel.hide()
	prompt_label.hide()

	status_label.text = "The lock clicks open..."

	if player != null and player.has_method("set_controls_enabled"):
		player.call("set_controls_enabled", false)

	door_blocker.set_deferred("disabled", true)

	if hunter != null and is_instance_valid(hunter):
		if hunter.has_method("stop_hunt"):
			hunter.call("stop_hunt")

	if warning_player != null:
		warning_player.stop()

	var tween := create_tween()

	tween.tween_property(
		door_leaf,
		"rotation:y",
		-PI * 0.5,
		0.8
	)

	await tween.finished

	status_label.text = "The exit is open. Loading the next floor..."

	completion_label.text = (
		"EXIT UNLOCKED\nLoading Level Three..."
	)

	completion_label.show()

	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	await get_tree().create_timer(1.0).timeout

	var scene_error := get_tree().change_scene_to_file(
		LEVEL_THREE_SCENE
	)

	if scene_error != OK:
		level_complete = false
		completion_label.hide()

		status_label.text = (
			"The door opened, but Level Three could not load (error %d)."
			% scene_error
		)

		push_error(
			"Could not load %s (error %d)."
			% [LEVEL_THREE_SCENE, scene_error]
		)

		if player != null and player.has_method("set_controls_enabled"):
			player.call("set_controls_enabled", true)


# ---------------------------------------------------------
# HINTS
# ---------------------------------------------------------

func _give_hint() -> void:
	if hint_count >= HINTS.size():
		feedback_label.text = "Lily has shared all her hints."
		return

	_show_lily_message(
		HINTS[hint_count],
		6.0
	)

	hint_count += 1
	_update_hint_button()


func _update_hint_button() -> void:
	if hint_button != null:
		hint_button.text = "Ask Lily (%d/3)" % hint_count


# ---------------------------------------------------------
# EXIT DISTANCE AND PROMPTS
# ---------------------------------------------------------

func _is_near_exit() -> bool:
	var exit_door := get_node_or_null("ExitDoor") as Node3D

	if player == null or exit_door == null:
		return false

	return (
		_xz_distance(
			player.global_position,
			exit_door.global_position
		) <= 4.5
	)


func _refresh_prompt() -> void:
	if puzzle_open or level_complete:
		prompt_label.hide()

	elif _is_near_exit():
		prompt_label.text = "Press E to enter the exit code."
		prompt_label.show()

	else:
		prompt_label.text = ""
		prompt_label.hide()


func _xz_distance(first: Vector3, second: Vector3) -> float:
	return Vector2(
		first.x - second.x,
		first.z - second.z
	).length()


# ---------------------------------------------------------
# HUNTER DIRECTION INDICATOR
# ---------------------------------------------------------

func _update_hunter_indicator() -> void:
	if hunter_indicator_label == null:
		return

	if hunter == null or not is_instance_valid(hunter):
		hunter_indicator_label.hide()
		return

	if player == null or not _hunter_has_started():
		hunter_indicator_label.hide()
		return

	var distance := _xz_distance(
		player.global_position,
		hunter.global_position
	)

	if distance > 32.0:
		hunter_indicator_label.hide()
		return

	var camera := player.get_node_or_null(
		"Head/SpringArm3D/Camera3D"
	) as Camera3D

	if camera == null:
		hunter_indicator_label.hide()
		return

	var local_direction := (
		camera.global_transform.basis.inverse()
		* (hunter.global_position - camera.global_position)
	)

	var direction_text := "AHEAD"

	if local_direction.z > 0.0:
		direction_text = "BEHIND"

		if absf(local_direction.x) > absf(local_direction.z) * 0.45:
			direction_text += (
				" RIGHT"
				if local_direction.x > 0.0
				else " LEFT"
			)

	elif absf(local_direction.x) > absf(local_direction.z) * 0.45:
		direction_text = (
			"RIGHT"
			if local_direction.x > 0.0
			else "LEFT"
		)

	hunter_indicator_label.text = (
		"HUNTER %.0fm - %s"
		% [distance, direction_text]
	)

	hunter_indicator_label.show()
