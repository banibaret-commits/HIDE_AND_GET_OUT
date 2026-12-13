
extends CharacterBody3D

signal player_caught

enum State {
	IDLE,
	WALKING,
	CHASING,
	ATTACKING,
	END
}


# --------------------------------------------------
# HUNTER STATE
# --------------------------------------------------

@export_group("Hunter State")
@export var current_state: State = State.IDLE
@export var hunt_started: bool = false


# --------------------------------------------------
# TEST CONFIGURATION
# --------------------------------------------------

@export_group("Test Configuration")
@export var enable_player_detection: bool = true
@export var enable_safe_zone: bool = true
@export var enable_attack: bool = false


# --------------------------------------------------
# DETECTION
# --------------------------------------------------

@export_group("Detection")
@export var player: Node3D
@export var sight_range: float = 12.0
@export var field_of_view: float = 140.0
@export var eye_height: float = 1.2
@export var player_eye_height: float = 0.45


# --------------------------------------------------
# SAFE ZONE
# --------------------------------------------------

@export_group("Safe Zone")
@export var safe_zone: Area3D

var player_inside_safe_zone: bool = false


# --------------------------------------------------
# CHASING
# --------------------------------------------------

@export_group("Chasing")
@export var chase_speed: float = 3.0
@export var chase_update_interval: float = 0.5
@export var chase_target_threshold: float = 0.8

var chase_update_timer: float = 0.0
var last_chase_target_position: Vector3 = Vector3.ZERO


# --------------------------------------------------
# ATTACK
# --------------------------------------------------

@export_group("Attack")
@export var attack_range: float = 1.5
@export var attack_duration: float = 2.5

var attack_timer: float = 0.0
var attack_uses_animation_signal: bool = false


# --------------------------------------------------
# PATROL
# --------------------------------------------------

@export_group("Patrol")
@export var waypoints: Array[Marker3D] = []
@export var walk_speed: float = 3.0
@export var wait_time: float = 0.2

var current_waypoint_index: int = -1
var wait_timer: float = 0.0
var is_waiting: bool = false
var target_position: Vector3


# --------------------------------------------------
# HUNT START
# --------------------------------------------------

@export_group("Hunt Start")
@export var auto_start_delay: float = 1.5

var start_timer: float = 0.0


# --------------------------------------------------
# MOVEMENT
# --------------------------------------------------

@export_group("Movement")
@export var turn_speed: float = 8.0
@export var accel_speed: float = 10.0
@export var face_positive_z: bool = true

var gravity: float = ProjectSettings.get_setting(
	"physics/3d/default_gravity"
)


# --------------------------------------------------
# ANIMATION
# --------------------------------------------------

@export_group("Animation")
@export var animator: HunterAnimator


# --------------------------------------------------
# GAME OVER HUD
# --------------------------------------------------

var game_over_label: Label


# --------------------------------------------------
# NAVIGATION
# --------------------------------------------------

var nav_agent: NavigationAgent3D


# --------------------------------------------------
# READY
# --------------------------------------------------

func _ready() -> void:

	add_to_group("hunters")
	_fit_hunter_model()
	_add_visibility_beacon()

	current_state = State.IDLE
	start_timer = auto_start_delay

	nav_agent = get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if nav_agent == null:
		nav_agent = NavigationAgent3D.new()
		nav_agent.name = "NavigationAgent3D"
		add_child(nav_agent)

	nav_agent.path_desired_distance = 0.25
	nav_agent.target_desired_distance = 0.35
	nav_agent.path_max_distance = 1.5
	nav_agent.radius = 0.35

	# Only create the Game Over HUD for the attack test.
	if enable_attack:
		create_game_over_hud()

	if animator:
		animator.play_idle()

		if animator.anim_player:

			var anim_player := animator.anim_player

			if not anim_player.animation_finished.is_connected(
				_on_animation_finished
			):
				anim_player.animation_finished.connect(
					_on_animation_finished
				)

	if safe_zone != null and enable_safe_zone:

		safe_zone.monitoring = true

		if player is PhysicsBody3D:
			safe_zone.collision_mask = (
				safe_zone.collision_mask
				| player.collision_layer
			)

	await get_tree().physics_frame

	var map_rid := nav_agent.get_navigation_map()

	while map_rid.is_valid() and NavigationServer3D.map_get_iteration_id(map_rid) == 0:
		await get_tree().physics_frame
	if not map_rid.is_valid():
		push_error("Hunter has no navigation map; it cannot patrol or chase.")


func _fit_hunter_model() -> void:
	var model := get_node_or_null("HunterModel") as Node3D
	if model == null:
		return

	var model_bounds := AABB()
	var has_bounds := false
	for node in model.find_children("*", "VisualInstance3D", true, false):
		var visual := node as VisualInstance3D
		var visual_to_model := model.global_transform.affine_inverse() * visual.global_transform
		var visual_bounds := visual.get_aabb() * visual_to_model
		if visual_bounds.size.y <= 0.001:
			continue
		model_bounds = visual_bounds if not has_bounds else model_bounds.merge(visual_bounds)
		has_bounds = true

	if not has_bounds:
		push_error("HunterModel has no visible mesh bounds to fit.")
		return

	var normalized_scale := 1.85 / model_bounds.size.y
	model.scale = Vector3.ONE * normalized_scale
	model.position.y = -model_bounds.position.y * normalized_scale


func _add_visibility_beacon() -> void:
	var beacon := MeshInstance3D.new()
	beacon.name = "HunterVisibilityBeacon"
	var sphere := SphereMesh.new()
	sphere.radius = 0.14
	sphere.height = 0.28
	beacon.mesh = sphere
	beacon.position.y = 2.15

	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(1.0, 0.08, 0.04)
	material.emission_enabled = true
	material.emission = Color(1.0, 0.02, 0.0)
	material.emission_energy_multiplier = 2.5
	beacon.material_override = material
	beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(beacon)


# --------------------------------------------------
# GAME OVER HUD
# --------------------------------------------------

func create_game_over_hud() -> void:

	var canvas := CanvasLayer.new()
	canvas.name = "GameHUD"
	add_child(canvas)

	game_over_label = Label.new()
	game_over_label.name = "GameOverLabel"

	game_over_label.text = "GAME OVER\nYou were killed."

	game_over_label.set_anchors_preset(
		Control.PRESET_CENTER
	)

	game_over_label.position = Vector2(-250, -80)
	game_over_label.size = Vector2(500, 160)

	game_over_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	game_over_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	game_over_label.add_theme_font_size_override(
		"font_size", 40
	)

	game_over_label.add_theme_color_override(
		"font_color", Color.RED
	)

	game_over_label.visible = false

	canvas.add_child(game_over_label)


func show_game_over() -> void:

	if game_over_label == null:
		create_game_over_hud()

	if game_over_label:
		game_over_label.visible = true


func configure_for_game(
	target_player: Node3D,
	protected_zone: Area3D,
	patrol_points: Array[Marker3D]
) -> void:

	player = target_player
	safe_zone = protected_zone
	enable_player_detection = player != null
	enable_safe_zone = safe_zone != null
	enable_attack = true

	if waypoints.is_empty():
		waypoints = patrol_points

	if player == null:
		push_warning("Hunter was configured without a player.")
	if safe_zone == null:
		push_warning("Hunter was configured without a safe zone.")
	if waypoints.is_empty():
		push_warning("Hunter was configured without patrol waypoints.")

	if safe_zone != null:
		safe_zone.monitoring = true
		if player is PhysicsBody3D:
			safe_zone.collision_mask |= player.collision_layer


# --------------------------------------------------
# PHYSICS PROCESS
# --------------------------------------------------

func _physics_process(delta: float) -> void:

	if not is_on_floor():
		velocity.y -= gravity * delta

	if not hunt_started and auto_start_delay > 0.0:
		start_timer -= delta

		if start_timer <= 0.0:
			hunt_started = true

	match current_state:

		State.IDLE:
			handle_idle_state(delta)

		State.WALKING:
			handle_walking_state(delta)

		State.CHASING:
			handle_chasing_state(delta)

		State.ATTACKING:
			handle_attacking_state(delta)

		State.END:
			velocity.x = 0.0
			velocity.z = 0.0

	move_and_slide()


# ==================================================
# IDLE
# ==================================================

func handle_idle_state(delta: float) -> void:

	velocity.x = move_toward(
		velocity.x,
		0.0,
		accel_speed * delta
	)

	velocity.z = move_toward(
		velocity.z,
		0.0,
		accel_speed * delta
	)

	if animator:
		animator.play_idle()

	if hunt_started and not waypoints.is_empty():

		current_state = State.WALKING
		current_waypoint_index = -1

		set_next_waypoint()


# ==================================================
# WALKING
# ==================================================

func handle_walking_state(delta: float) -> void:

	if not hunt_started:
		current_state = State.IDLE
		return

	if waypoints.is_empty():
		current_state = State.IDLE
		return

	if enable_player_detection and can_see_player():

		current_state = State.CHASING
		is_waiting = false

		velocity.x = 0.0
		velocity.z = 0.0

		chase_update_timer = 0.0
		last_chase_target_position = player.global_position

		_set_navigation_target(player.global_position)

		return

	if is_waiting:

		velocity.x = move_toward(
			velocity.x,
			0.0,
			accel_speed * delta
		)

		velocity.z = move_toward(
			velocity.z,
			0.0,
			accel_speed * delta
		)

		if animator:
			animator.play_idle()

		wait_timer -= delta

		if wait_timer <= 0.0:

			is_waiting = false
			set_next_waypoint()

		return

	var horizontal_distance := Vector2(
		global_position.x - target_position.x,
		global_position.z - target_position.z
	).length()

	if horizontal_distance < 0.7:

		velocity.x = move_toward(
			velocity.x,
			0.0,
			accel_speed * delta
		)

		velocity.z = move_toward(
			velocity.z,
			0.0,
			accel_speed * delta
		)

		is_waiting = true
		wait_timer = wait_time

		if animator:
			animator.play_idle()

		return

	if nav_agent.is_navigation_finished():

		velocity.x = move_toward(
			velocity.x,
			0.0,
			accel_speed * delta
		)

		velocity.z = move_toward(
			velocity.z,
			0.0,
			accel_speed * delta
		)

		return

	var next_position: Vector3 = nav_agent.get_next_path_position()

	var direction: Vector3 = next_position - global_position
	direction.y = 0.0

	if direction.length() < 0.08:
		return

	direction = direction.normalized()

	var target_velocity: Vector3 = direction * walk_speed

	velocity.x = move_toward(
		velocity.x,
		target_velocity.x,
		accel_speed * delta
	)

	velocity.z = move_toward(
		velocity.z,
		target_velocity.z,
		accel_speed * delta
	)

	rotate_towards(direction, delta)

	if animator:
		animator.play_walk()


# ==================================================
# CHASING
# ==================================================

func handle_chasing_state(delta: float) -> void:

	if player == null:
		return

	if enable_safe_zone and is_player_in_safe_zone():

		return_to_patrol()
		return

	var distance_to_player := Vector2(
		global_position.x - player.global_position.x,
		global_position.z - player.global_position.z
	).length()

	if enable_attack and distance_to_player <= attack_range:

		start_attack()
		return

	chase_update_timer -= delta

	if chase_update_timer <= 0.0:

		var player_moved_distance := last_chase_target_position.distance_to(
			player.global_position
		)

		if player_moved_distance >= chase_target_threshold:

			_set_navigation_target(player.global_position)
			last_chase_target_position = player.global_position

		chase_update_timer = chase_update_interval

	if nav_agent.is_navigation_finished():

		velocity.x = 0.0
		velocity.z = 0.0

		return

	var next_position: Vector3 = nav_agent.get_next_path_position()

	var direction: Vector3 = next_position - global_position
	direction.y = 0.0

	if direction.length() < 0.08:

		velocity.x = 0.0
		velocity.z = 0.0

		return

	direction = direction.normalized()

	velocity.x = direction.x * chase_speed
	velocity.z = direction.z * chase_speed

	rotate_towards(direction, delta)

	if animator:
		animator.play_chase()


# ==================================================
# RETURN TO PATROL
# ==================================================

func return_to_patrol() -> void:

	current_state = State.WALKING

	is_waiting = false
	wait_timer = 0.0

	chase_update_timer = 0.0
	last_chase_target_position = Vector3.ZERO

	velocity.x = 0.0
	velocity.z = 0.0

	if animator:
		animator.play_idle()

	set_next_waypoint()


# ==================================================
# ATTACKING
# ==================================================

func start_attack() -> void:

	if current_state == State.ATTACKING:
		return

	current_state = State.ATTACKING

	velocity.x = 0.0
	velocity.z = 0.0

	attack_timer = attack_duration
	attack_uses_animation_signal = false

	if animator and animator.anim_player:

		var anim_player := animator.anim_player

		if anim_player.has_animation("StealthAssassination"):

			attack_uses_animation_signal = true
			animator.play_attack()


func handle_attacking_state(delta: float) -> void:

	if enable_safe_zone and is_player_in_safe_zone():
		return_to_patrol()
		return

	velocity.x = 0.0
	velocity.z = 0.0

	if not attack_uses_animation_signal:

		attack_timer -= delta

		if attack_timer <= 0.0:
			finish_attack()


func _on_animation_finished(anim_name: StringName) -> void:

	if current_state != State.ATTACKING:
		return

	if anim_name == "StealthAssassination":
		finish_attack()


func finish_attack() -> void:

	if current_state != State.ATTACKING:
		return

	if enable_safe_zone and is_player_in_safe_zone():
		return_to_patrol()
		return

	current_state = State.END

	velocity = Vector3.ZERO

	# Make the player disappear.
	if player != null:

		for node in player.find_children("*", "VisualInstance3D", true, false):
			var visual := node as VisualInstance3D
			visual.visible = false
		disable_player_collisions(player)

		player.set_process(false)
		player.set_physics_process(false)

	# Display the Game Over message.
	show_game_over()
	player_caught.emit()


func disable_player_collisions(node: Node) -> void:

	for child in node.get_children():

		if child is CollisionShape3D:
			child.disabled = true

		elif child is CollisionPolygon3D:
			child.disabled = true

		disable_player_collisions(child)


# ==================================================
# PLAYER DETECTION
# ==================================================

func can_see_player() -> bool:

	if player == null:
		return false

	if enable_safe_zone and is_player_in_safe_zone():
		return false

	var distance := global_position.distance_to(
		player.global_position
	)

	if distance > sight_range:
		return false

	var direction_to_player := player.global_position - global_position
	direction_to_player.y = 0.0

	if direction_to_player.length() < 0.001:
		return true

	direction_to_player = direction_to_player.normalized()

	var forward := global_transform.basis.z

	if not face_positive_z:
		forward = -forward

	forward.y = 0.0
	forward = forward.normalized()

	var dot_product: float = clampf(
		forward.dot(direction_to_player),
		-1.0,
		1.0
	)

	var angle := rad_to_deg(acos(dot_product))

	if angle > field_of_view / 2.0:
		return false

	var eye_position := global_position + Vector3.UP * eye_height

	var player_position := player.global_position + Vector3.UP * player_eye_height

	var query := PhysicsRayQueryParameters3D.create(
		eye_position,
		player_position
	)

	query.exclude = [get_rid()]
	query.collision_mask = 0xFFFFFFFF

	var result := get_world_3d().direct_space_state.intersect_ray(query)

	if result.is_empty():
		return false

	var hit_object: Object = result["collider"]
	var hit_node := hit_object as Node

	if hit_node == player:
		return true

	if hit_node != null and player.is_ancestor_of(hit_node):
		return true

	return false


# ==================================================
# SAFE ZONE DETECTION
# ==================================================

func is_player_in_safe_zone() -> bool:

	if safe_zone == null or player == null:
		return false

	if not player is PhysicsBody3D:
		return false

	var body_shape := player.get_node_or_null("CollisionShape3D") as CollisionShape3D
	var zone_shape := safe_zone.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if body_shape == null or zone_shape == null or not zone_shape.shape is BoxShape3D:
		return safe_zone.overlaps_body(player)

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
		return safe_zone.overlaps_body(player)

	var local_center := zone_shape.to_local(body_shape.global_position)
	var zone_box := zone_shape.shape as BoxShape3D
	var zone_extents := zone_box.size * 0.5
	return (
		absf(local_center.x) <= zone_extents.x + body_extents.x
		and absf(local_center.y) <= zone_extents.y + body_extents.y
		and absf(local_center.z) <= zone_extents.z + body_extents.z
	)


# ==================================================
# ROTATION
# ==================================================

func rotate_towards(direction: Vector3, delta: float) -> void:

	var desired_yaw: float

	if face_positive_z:
		desired_yaw = atan2(direction.x, direction.z)
	else:
		desired_yaw = atan2(-direction.x, -direction.z)

	rotation.y = lerp_angle(
		rotation.y,
		desired_yaw,
		turn_speed * delta
	)


# ==================================================
# PATROL
# ==================================================

func set_next_waypoint() -> void:

	if waypoints.is_empty():
		push_warning("No waypoints assigned!")
		return

	var next_index := randi_range(0, waypoints.size() - 1)
	if waypoints.size() > 1 and next_index == current_waypoint_index:
		next_index = (next_index + randi_range(1, waypoints.size() - 1)) % waypoints.size()
	current_waypoint_index = next_index

	var next_waypoint: Marker3D = waypoints[current_waypoint_index]

	if next_waypoint == null:

		push_error(
			"Waypoint %d is NULL!" % current_waypoint_index
		)

		return

	target_position = next_waypoint.global_position
	_set_navigation_target(target_position)


func _set_navigation_target(world_target: Vector3) -> void:
	var map_rid := nav_agent.get_navigation_map()
	if not map_rid.is_valid():
		push_error("Hunter cannot set a target without a navigation map.")
		return

	var ground_target := world_target
	ground_target.y = global_position.y
	nav_agent.target_position = NavigationServer3D.map_get_closest_point(
		map_rid,
		ground_target
	)


# ==================================================
# STOP HUNT
# ==================================================

func stop_hunt() -> void:

	hunt_started = false
	current_state = State.IDLE
	is_waiting = false

	velocity.x = 0.0
	velocity.z = 0.0

	if animator:
		animator.play_idle()


# ==================================================
# START HUNT
# ==================================================

func start_hunt() -> void:

	hunt_started = true

	if current_state == State.IDLE:

		current_waypoint_index = -1
		current_state = State.WALKING

		set_next_waypoint()
