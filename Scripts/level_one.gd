extends Node3D

enum HunterState {
	IDLE,
	WALKING,
	CHASING,
	ATTACKING,
	END
}

const LEVEL_TWO_SCENE := "res://Scenes/level_two.tscn"
const EXIT_CODE := "6528"
const HUNTER_WARNING_DISTANCE := 18.0
const HUNTER_WARNING_RESET_DISTANCE := 20.0
const HUNTER_WARNING_REPEAT_SECONDS := 7.0
const HORROR_MUSIC := preload(
	"res://Assets/Horror SFX Volume 1 - Drones 1 OGG/Horror Pack 1/Drones/horror_01_drone_01.ogg"
)
const WARNING_MUSIC := preload(
	"res://Assets/Horror SFX Volume 1 - Drones 1 OGG/Horror Pack 1/Drones/horror_01_drone_02.ogg"
)
const HINTS: Array[String] = [
	"The heading on the wall is LOST. Use those letters in that order.",
	"Count each letter in LOST in the sentence beneath the heading.",
	"The four-digit door code is 6528."
]
const SAFE_ZONE_SIZE := Vector3(2.4, 3.6, 2.4)
const SAFE_ZONE_POSITIONS: Array[Vector3] = [
	Vector3(-6.5, 0.75, 6.0),
	Vector3(-3.5, 0.75, 6.0),
	Vector3(-1.0, 0.75, 8.0),
	Vector3(-1.0, 0.75, 11.0)
]
const PATROL_POSITIONS: Array[Vector3] = [
	Vector3(-8.0, 0.5, 5.0),
	Vector3(-7.0, 0.5, 7.0),
	Vector3(-5.0, 0.5, 6.0),
	Vector3(-3.0, 0.5, 6.0),
	Vector3(-1.0, 0.5, 6.0),
	Vector3(-1.0, 0.5, 8.0),
	Vector3(-1.0, 0.5, 10.0),
	Vector3(-1.0, 0.5, 12.0),
	Vector3(-6.0, 0.5, 13.0),
	Vector3(-8.0, 0.5, 13.0)
]

@onready var first_floor: Node3D = $First_Floor
@onready var player: CharacterBody3D = $Player
@onready var hunter: CharacterBody3D = _find_hunter_controller()
@onready var door_leaf: Node3D = $Door/Sketchfab_model/edda2754bf9e423fadf709f11c24ee52_fbx/RootNode/door
@onready var door_mesh: MeshInstance3D = door_leaf.get_node("door") as MeshInstance3D
@onready var door_blocker: CollisionShape3D = door_mesh.get_node(
	"StaticBody3D/CollisionShape3D"
) as CollisionShape3D
@onready var navigation_agent: NavigationAgent3D = lily.get_node_or_null(
	"NavigationAgent3D"
) as NavigationAgent3D
@onready var hunter: CharacterBody3D = $Hunter

var door_light: OmniLight3D
var warning_player: AudioStreamPlayer
var safe_zones: Array[Area3D] = []
var active_safe_zone: Area3D
var safe_zone_red_material: StandardMaterial3D
var safe_zone_green_material: StandardMaterial3D
var hud: CanvasLayer
var status_label: Label
var prompt_label: Label
var dialogue_label: Label
var instructions_label: Label
var fps_label: Label
var puzzle_panel: PanelContainer
var answer_input: LineEdit
var puzzle_feedback_label: Label
var hint_button: Button

var safe_zones: Array[Area3D] = []
var patrol_points: Array[Marker3D] = []
var selected_safe_zone: Area3D
var retreating_safe_zone: Area3D
var puzzle_open: bool = false
var door_transition_started: bool = false
var game_finished: bool = false
var hunter_detected: bool = false
var player_reached_safe_zone: bool = false
var safe_zone_timer: float = 0.0
var hint_count: int = 0
var puzzle_hint_timer: float = 0.0
var is_talking: bool = false
var dialogue_timer: float = 0.0
var fps_timer: float = 0.0
var low_fps_samples: int = 0
var high_fps_samples: int = 0
var story_timer: float = 0.0
var next_story_time: float = 60.0
var hunter_was_chasing: bool = false
var hunter_was_near: bool = false
var hunter_warning_cooldown: float = 0.0
var player_is_hidden: bool = false


func _ready() -> void:
	randomize()
	_build_hud()
	_create_safe_zones()
	_create_patrol_points()
	_create_door_light()
	_start_horror_music()
	_setup_hunter_support()
	_setup_atmosphere()

	player.add_to_group("players")
	player.set_meta("is_safe", false)
	player.call("set_controls_enabled", true)
	if not hunter.has_method("configure_for_game"):
		push_error("The Hunter node needs the hunter.gd controller.")
		return
	if not hunter.has_signal("player_caught"):
		push_error("The Hunter controller needs to emit player_caught.")
		return

	if not hunter.is_connected("player_caught", _on_player_caught):
		hunter.connect("player_caught", _on_player_caught)

	status_label.text = "Look for the wall sign marked LOST, then enter the four counts at the exit."
	_refresh_prompt()

	hunter.set("waypoints", patrol_points)
	hunter.call("configure_for_game", player, safe_zones[0], patrol_points)
	if hunter.has_method("start_hunt"):
		hunter.call("start_hunt")
	else:
		push_error("The Hunter controller needs a start_hunt() method.")
		return

func _start_horror_music() -> void:
	var music := AudioStreamPlayer.new()
	music.name = "HorrorMusic"
	music.stream = HORROR_MUSIC
	music.volume_db = -18.0
	add_child(music)
	if music.stream is AudioStreamOggVorbis:
		var ogg_stream := music.stream as AudioStreamOggVorbis
		ogg_stream.loop = true
	music.play()


func _physics_process(delta: float) -> void:
	hunter_warning_cooldown = maxf(0.0, hunter_warning_cooldown - delta)
	_keep_inside_first_floor(player)
	_keep_inside_first_floor(lily)
	_update_hunter_state()
	_update_lily()
	_update_safe_zone_state()
	_update_hints_and_stories(delta)
	_refresh_prompt()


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
				viewport.scaling_3d_scale = maxf(0.55, viewport.scaling_3d_scale - 0.1)
				low_fps_samples = 0
		elif current_fps > 45:
			high_fps_samples += 1
			low_fps_samples = 0
			if high_fps_samples >= 6 and viewport.scaling_3d_scale < 0.85:
				viewport.scaling_3d_scale = minf(0.85, viewport.scaling_3d_scale + 0.05)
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
			Color(0.5, 1.0, 0.62) if current_fps >= 30 else Color(1.0, 0.62, 0.35)
		)

	if not is_talking:
		return

	_keep_inside_first_floor(player)
	_update_hunter_state(delta)
	_update_hunter_retreat()
	_update_safe_zone_visuals()
	_update_puzzle_hints(delta)
	_refresh_prompt()


func _unhandled_input(event: InputEvent) -> void:
	if game_finished or door_transition_started:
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
	status_label.position = Vector2(24, 132)
	status_label.size = Vector2(1000, 40)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.add_theme_font_size_override("font_size", 18)
	status_label.add_theme_color_override("font_color", Color.WHITE)
	hud.add_child(status_label)

	instructions_label = Label.new()
	instructions_label.text = (
		"OBJECTIVE\n"
		+ "1. Find the wall sign marked LOST.\n"
		+ "2. Count L, O, S, then T in its sentence (ignore case); enter the four counts at the exit.\n"
		+ "3. The hunter starts patrolling after 4 seconds; hide in the glowing green zone if he spots you."
	)
	instructions_label.position = Vector2(24, 18)
	instructions_label.size = Vector2(1080, 106)
	instructions_label.add_theme_font_size_override("font_size", 16)
	instructions_label.add_theme_color_override("font_color", Color(0.91, 0.95, 1.0))
	instructions_label.add_theme_color_override("font_shadow_color", Color(0.015, 0.025, 0.05, 0.9))
	instructions_label.add_theme_constant_override("shadow_offset_x", 1)
	instructions_label.add_theme_constant_override("shadow_offset_y", 1)
	hud.add_child(instructions_label)

	var controls_label := Label.new()
	controls_label.text = "WASD / Arrows: move   Mouse: look   Space: jump   E: interact   Click: capture mouse   Esc: release"
	controls_label.position = Vector2(24, 176)
	controls_label.size = Vector2(900, 30)
	controls_label.add_theme_font_size_override("font_size", 16)
	controls_label.add_theme_color_override("font_color", Color.WHITE)
	hud.add_child(controls_label)

	fps_label = Label.new()
	fps_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	fps_label.position = Vector2(-250, 18)
	fps_label.size = Vector2(226, 28)
	fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	fps_label.add_theme_font_size_override("font_size", 18)
	fps_label.add_theme_color_override("font_color", Color(0.5, 1.0, 0.62))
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
	instructions.text = (
		"On the wall sign, count every L, then O, then S, then T in the sentence below it. "
		+ "Ignore upper/lowercase and enter the four totals in that order."
	)
	instructions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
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


func _find_hunter_controller() -> CharacterBody3D:
	for node in get_tree().get_nodes_in_group("hunters"):
		if is_ancestor_of(node) and node is CharacterBody3D and node.has_method("configure_for_game"):
			return node as CharacterBody3D

	for node in find_children("*", "CharacterBody3D", true, false):
		if node.has_method("configure_for_game"):
			return node as CharacterBody3D
	return null


func _create_safe_zones() -> void:
	var zone_root := Node3D.new()
	zone_root.name = "SafeZones"
	first_floor.add_child(zone_root)

	for index in range(SAFE_ZONE_POSITIONS.size()):
		var zone := Area3D.new()
		zone.name = "SafeZone%d" % (index + 1)
		zone.position = SAFE_ZONE_POSITIONS[index]
		zone.collision_layer = 0
		zone.collision_mask = player.collision_layer
		zone.monitoring = true
		zone.add_to_group("safe_zones")
		zone_root.add_child(zone)

		var shape_node := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = SAFE_ZONE_SIZE
		shape_node.shape = shape
		zone.add_child(shape_node)

		var visual := MeshInstance3D.new()
		visual.name = "SafeZoneVisual"
		var mesh := BoxMesh.new()
		mesh.size = SAFE_ZONE_SIZE
		visual.mesh = mesh

		var material := StandardMaterial3D.new()
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color = Color(0.2, 0.65, 1.0, 0.16)
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		visual.material_override = material
		zone.add_child(visual)
		safe_zones.append(zone)


func _create_patrol_points() -> void:
	var waypoint_root := Node3D.new()
	waypoint_root.name = "Waypoints"
	first_floor.add_child(waypoint_root)

	for index in range(PATROL_POSITIONS.size()):
		var waypoint := Marker3D.new()
		waypoint.name = "PatrolPoint%d" % (index + 1)
		waypoint.position = PATROL_POSITIONS[index]
		waypoint.add_to_group("hunter_waypoints")
		waypoint_root.add_child(waypoint)
		patrol_points.append(waypoint)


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
	hunter.call("stop_hunt")
	warning_player.stop()
	door_blocker.set_deferred("disabled", true)
	if hunter.has_method("stop_hunt"):
		hunter.call("stop_hunt")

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
		if hunter.has_method("start_hunt"):
			hunter.call("start_hunt")


func _is_near_door() -> bool:
	return player.global_position.distance_to(door_leaf.global_position) <= 3.0


func _refresh_prompt() -> void:
	if puzzle_open or door_transition_started or game_finished:
		prompt_label.hide()
	elif _is_near_door():
		prompt_label.text = "Press E to enter the door code."
		prompt_label.show()
	else:
		prompt_label.text = "Find the wall clue and the locked exit."
		prompt_label.show()


func _update_hunter_state(delta: float) -> void:
	var hunter_state := int(hunter.get("current_state"))
	if (
		hunter_state == HunterState.CHASING
		and not hunter_detected
		and retreating_safe_zone == null
	):
		_begin_escape_sequence()

	if not hunter_detected or selected_safe_zone == null:
		return

	if _is_body_fully_inside_zone(player, selected_safe_zone):
		if not player_reached_safe_zone:
			player_reached_safe_zone = true
			player.set_meta("is_safe", true)
			hunter.set("enable_attack", false)
			status_label.text = "Safe. Stay inside the green zone."
		safe_zone_timer += delta
		if safe_zone_timer >= 2.0:
			_end_escape_sequence()
	elif player_reached_safe_zone:
		player_reached_safe_zone = false
		safe_zone_timer = 0.0
		player.set_meta("is_safe", false)
		hunter.set("enable_attack", true)
		status_label.text = "You left the safe zone. Get back inside!"


func _begin_escape_sequence() -> void:
	selected_safe_zone = _choose_safe_zone()
	if selected_safe_zone == null:
		push_error("No safe zone is available for the player.")
		return

	var follow_target := player.global_position - player.global_transform.basis.z * 1.4
	var hunter_chasing := int(hunter.get("current_state")) == 2
	if hunter_chasing and active_safe_zone != null:
		follow_target = active_safe_zone.global_position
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

func _choose_safe_zone() -> Area3D:
	var available_zones: Array[Area3D] = []
	for zone in safe_zones:
		if not _is_body_fully_inside_zone(player, zone):
			available_zones.append(zone)
	if available_zones.is_empty():
		available_zones.assign(safe_zones)
	return available_zones.pick_random() if not available_zones.is_empty() else null


func _update_hunter_retreat() -> void:
	if retreating_safe_zone == null:
		return
	if not _is_body_fully_inside_zone(player, retreating_safe_zone):
		hunter.set("safe_zone", null)
		retreating_safe_zone = null
		return
	if hunter.global_position.distance_to(retreating_safe_zone.global_position) >= 4.0:
		hunter.set("safe_zone", null)
		retreating_safe_zone = null


func _update_safe_zone_visuals() -> void:
	for zone in safe_zones:
		var visual := zone.get_node_or_null("SafeZoneVisual") as MeshInstance3D
		if visual == null:
			continue
		var material := visual.material_override as StandardMaterial3D
		if zone == selected_safe_zone:
			material.albedo_color = (
				Color(0.1, 1.0, 0.2, 0.28)
				if player_reached_safe_zone
				else Color(1.0, 0.8, 0.15, 0.22)
			)
		else:
			material.albedo_color = Color(0.2, 0.65, 1.0, 0.16)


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
		body_extents.y = maxf(
			capsule_shape.height * body_basis.y.length() * 0.5,
			body_extents.x
		)
	elif shape is BoxShape3D:
		var box_shape := shape as BoxShape3D
		body_extents = box_shape.size * 0.5
	else:
		return zone.overlaps_body(body)

	var local_center := zone_shape.to_local(body_shape.global_position)
	var zone_box := zone_shape.shape as BoxShape3D
	var available_extents := zone_box.size * 0.5 - body_extents
	return (
		available_extents.x >= 0.0
		and available_extents.y >= 0.0
		and available_extents.z >= 0.0
		and absf(local_center.x) <= available_extents.x
		and absf(local_center.y) <= available_extents.y
		and absf(local_center.z) <= available_extents.z
	)


func _update_puzzle_hints(delta: float) -> void:
	if puzzle_open and not hunter_detected:
		puzzle_hint_timer += delta
		if hint_count < HINTS.size() and puzzle_hint_timer >= 18.0:
			_give_hint()
			puzzle_hint_timer = 0.0
		return

	if is_talking or puzzle_open:
		return
	if int(hunter.get("current_state")) == 2:
		return

	story_timer += delta
	if story_timer >= next_story_time:
		story_timer = 0.0
		next_story_time = randf_range(60.0, 100.0)
		_show_lily_message(STORIES.pick_random(), 6.0)


func _give_hint() -> void:
	if hint_count >= HINTS.size():
		puzzle_feedback_label.text = "All three hints have been revealed."
		return
	puzzle_feedback_label.text = HINTS[hint_count]
	hint_count += 1
	_update_hint_button()


func _update_hint_button() -> void:
	if hint_button != null:
		hint_button.text = "Show hint (%d/3)" % hint_count


func _end_escape_sequence() -> void:
	hunter_detected = false
	player_reached_safe_zone = false
	safe_zone_timer = 0.0
	player.set_meta("is_safe", false)
	retreating_safe_zone = selected_safe_zone
	selected_safe_zone = null
	hunter.set("safe_zone", retreating_safe_zone)
	hunter.set("enable_attack", true)
	if hunter.has_method("return_to_patrol"):
		hunter.call("return_to_patrol")
	status_label.text = "The Hunter has returned to his patrol. Keep searching for the exit code."


func _xz_distance(first: Vector3, second: Vector3) -> float:
	return Vector2(first.x - second.x, first.z - second.z).length()


func _setup_hunter_support() -> void:
	for node in get_tree().get_nodes_in_group("safe_zones"):
		if node is Area3D and first_floor.is_ancestor_of(node):
			safe_zones.append(node as Area3D)

	if safe_zones.is_empty():
		push_error("Level One requires at least one safe zone.")
	else:
		active_safe_zone = safe_zones.pick_random()
		hunter.set("safe_zone", active_safe_zone)

	safe_zone_red_material = _create_safe_zone_material(
		Color(0.55, 0.08, 0.08, 0.45),
		Color(0.22, 0.01, 0.01)
	)
	safe_zone_green_material = _create_safe_zone_material(
		Color(0.12, 0.95, 0.32, 0.55),
		Color(0.05, 0.7, 0.1)
	)
	_refresh_safe_zone_markers()

	warning_player = AudioStreamPlayer.new()
	warning_player.name = "HunterWarning"
	warning_player.stream = WARNING_MUSIC
	warning_player.volume_db = -10.0
	if warning_player.stream is AudioStreamOggVorbis:
		var ogg_stream := warning_player.stream as AudioStreamOggVorbis
		ogg_stream.loop = true
	add_child(warning_player)


func _setup_atmosphere() -> void:
	_add_visible_lamp("WarmRoomLamp", Color(1.0, 0.58, 0.28))
	_add_visible_lamp("ColdHallLamp", Color(0.55, 0.72, 1.0))

	var flicker_timer := Timer.new()
	flicker_timer.name = "AtmosphereFlicker"
	flicker_timer.wait_time = 0.35
	flicker_timer.autostart = true
	flicker_timer.timeout.connect(_on_atmosphere_flicker)
	add_child(flicker_timer)


func _add_visible_lamp(lamp_name: String, bulb_color: Color) -> void:
	var lamp := get_node_or_null(lamp_name) as OmniLight3D
	if lamp == null:
		push_error("Missing ceiling lamp: %s." % lamp_name)
		return

	var shade := MeshInstance3D.new()
	shade.name = "VisibleLampShade"
	var shade_mesh := CylinderMesh.new()
	shade_mesh.top_radius = 0.3
	shade_mesh.bottom_radius = 0.18
	shade_mesh.height = 0.28
	shade.mesh = shade_mesh
	shade.position.y = 0.16
	var shade_material := StandardMaterial3D.new()
	shade_material.albedo_color = Color(0.07, 0.085, 0.12)
	shade_material.roughness = 0.72
	shade.material_override = shade_material
	lamp.add_child(shade)

	var bulb := MeshInstance3D.new()
	bulb.name = "VisibleLampBulb"
	var bulb_mesh := SphereMesh.new()
	bulb_mesh.radius = 0.15
	bulb_mesh.height = 0.3
	bulb.mesh = bulb_mesh
	bulb.position.y = -0.07
	var bulb_material := StandardMaterial3D.new()
	bulb_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bulb_material.albedo_color = bulb_color
	bulb_material.emission_enabled = true
	bulb_material.emission = bulb_color
	bulb_material.emission_energy_multiplier = 2.2
	bulb.material_override = bulb_material
	lamp.add_child(bulb)


func _on_atmosphere_flicker() -> void:
	var warm_lamp := get_node_or_null("WarmRoomLamp") as OmniLight3D
	var cold_lamp := get_node_or_null("ColdHallLamp") as OmniLight3D
	if warm_lamp != null:
		warm_lamp.light_energy = randf_range(1.6, 2.0)
	if cold_lamp != null:
		cold_lamp.light_energy = randf_range(0.95, 1.3)


func _create_safe_zone_material(color: Color, emission: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = emission
	material.emission_energy_multiplier = 1.4
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


func _update_hunter_state() -> void:
	var hunter_chasing := int(hunter.get("current_state")) == 2
	var player_hidden := bool(hunter.call("is_player_in_safe_zone"))
	var warning_distance := (
		HUNTER_WARNING_RESET_DISTANCE if hunter_was_near else HUNTER_WARNING_DISTANCE
	)
	var hunter_near := (
		bool(hunter.get("hunt_started"))
		and not player_hidden
		and _xz_distance(player.global_position, hunter.global_position) <= warning_distance
	)
	if hunter_chasing and not hunter_was_chasing:
		warning_player.play()
		_show_lily_message("The hunter sees you! Follow me to the safe place.", 4.0)
		status_label.text = "HIDE! Reach the green safe zone before the hunter catches you."
		hunter_warning_cooldown = HUNTER_WARNING_REPEAT_SECONDS
	elif not hunter_chasing and hunter_was_chasing:
		warning_player.stop()
		if player_hidden:
			status_label.text = "Safe! The hunter cannot see you here."
		elif not door_transition_started:
			status_label.text = "The hunter has lost you. Continue solving the clue."
	elif not hunter_chasing and hunter_near and not hunter_was_near:
		warning_player.play()
		_show_lily_message("The hunter is close! Run to the glowing green safe zone now.", 5.0)
		status_label.text = "Lily warns the hunter is nearby! Run to the green safe zone."
		hunter_warning_cooldown = HUNTER_WARNING_REPEAT_SECONDS
	elif not hunter_chasing and not hunter_near and hunter_was_near:
		warning_player.stop()
		if player_hidden:
			status_label.text = "Safe! The hunter cannot see you here."
		else:
			status_label.text = "The hunter has moved away. Continue solving the clue."
	elif (hunter_chasing or hunter_near) and not player_hidden and hunter_warning_cooldown <= 0.0:
		warning_player.play()
		_show_lily_message("Keep moving! The hunter is still nearby; run to the green safe zone.", 5.0)
		status_label.text = "The hunter is still nearby. Keep running to the green safe zone."
		hunter_warning_cooldown = HUNTER_WARNING_REPEAT_SECONDS
	if not hunter_chasing and not hunter_near:
		hunter_warning_cooldown = 0.0
	hunter_was_near = hunter_near
	hunter_was_chasing = hunter_chasing
	if active_safe_zone != null:
		hunter.set("safe_zone", active_safe_zone)


func _update_safe_zone_state() -> void:
	if active_safe_zone == null:
		return
	var hidden := bool(hunter.call("is_player_in_safe_zone"))
	if hidden == player_is_hidden:
		return
	player_is_hidden = hidden
	_refresh_safe_zone_markers()
	if hidden and hunter_was_chasing:
		status_label.text = "Safe! The hunter cannot see you here."
		warning_player.stop()


func _refresh_safe_zone_markers() -> void:
	for zone in safe_zones:
		var marker := zone.get_node_or_null("SafeZoneFloor") as MeshInstance3D
		if marker == null:
			continue
		marker.material_override = (
			safe_zone_green_material
			if zone == active_safe_zone
			else safe_zone_red_material
		)
