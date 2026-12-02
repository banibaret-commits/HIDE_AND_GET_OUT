
extends Node3D

# ==========================================
# 1. STATE VALUES
# Must match Lily.gd
# ==========================================

enum LilyState {
	IDLE,
	WALK,
	RUN,
	FLOAT
}


# ==========================================
# 2. INSPECTOR ASSIGNMENTS
# ==========================================

@export_group("Characters")

@export var player: CharacterBody3D
@export var lily: CharacterBody3D
@export var hunter: Node3D


@export_group("Areas")

@export var door_area: Area3D
@export var hunter_sight_area: Area3D


@export_group("Safe Zones")

@export var safe_zones: Array[Area3D] = []


@export_group("Dialogue")

@export var dialogue: CanvasLayer


# ==========================================
# 3. NAVIGATION
# ==========================================

var navigation_agent: NavigationAgent3D


# ==========================================
# 4. MOVEMENT SETTINGS
# ==========================================

@export_group("Movement")

@export var walk_speed: float = 2.0
@export var run_speed: float = 4.0

@export var stop_distance: float = 1.2
@export var movement_threshold: float = 0.15

@export var safe_zone_distance: float = 1.5


# ==========================================
# 5. HINT SETTINGS
# ==========================================

@export_group("Hints and Stories")

@export var stuck_time: float = 8.0
@export var dialogue_duration: float = 6.0
@export var max_dialogues: int = 4

var stationary_timer: float = 0.0
var dialogue_count: int = 0
var is_talking: bool = false


# ==========================================
# 6. GAME VARIABLES
# ==========================================

var player_passed_door: bool = false

var hunter_detected: bool = false
var hunter_disappeared: bool = false

var guiding_player: bool = false

var lily_reached_safe_zone: bool = false
var player_reached_safe_zone: bool = false

var safe_zone_sequence_started: bool = false

var selected_safe_zone: Area3D = null


# ==========================================
# 7. HINTS AND STORIES
# ==========================================

var hints = [
	"The puzzle has something to do with the number of objects in this room.",
	"Have you looked carefully at the objects around you?",
	"I think there is something important hidden nearby.",
	"Maybe the order of the objects is important?"
]

var stories = [
	"When I was alive, I used to collect little things I found in the forest.",
	"I once got lost during a camping trip. It was quite an adventure!",
	"I always wanted to become a detective. I loved solving mysteries.",
	"I used to tell stories around the campfire. Everyone loved them!"
]


# ==========================================
# 8. INITIALIZATION
# ==========================================

func _ready():

	randomize()

	if player == null:
		push_error("Assign Player in Floor Inspector!")
		return

	if lily == null:
		push_error("Assign Lily in Floor Inspector!")
		return

	navigation_agent = lily.get_node_or_null(
		"NavigationAgent3D"
	) as NavigationAgent3D

	if navigation_agent == null:
		push_error("Lily needs a NavigationAgent3D child!")
		return

	if door_area == null:
		push_error("Assign Door Area3D in Floor Inspector!")
		return

	if hunter_sight_area == null:
		push_error("Assign Hunter Sight Area3D in Floor Inspector!")
		return

	if safe_zones.size() != 4:
		push_error("Assign exactly four safe zones!")
		return

	for zone in safe_zones:

		if zone == null:
			push_error("One of the safe zones is missing!")
			return

		zone.monitoring = true

	navigation_agent.path_desired_distance = 0.5
	navigation_agent.target_desired_distance = 0.5

	door_area.monitoring = true
	hunter_sight_area.monitoring = true

	if not door_area.body_entered.is_connected(
		_on_door_body_entered
	):
		door_area.body_entered.connect(
			_on_door_body_entered
		)

	if not hunter_sight_area.body_entered.is_connected(
		_on_hunter_sight_body_entered
	):
		hunter_sight_area.body_entered.connect(
			_on_hunter_sight_body_entered
		)

	player.set_meta("is_safe", false)

	print("Floor controller initialized.")
	print("Lily is waiting for the player.")


# ==========================================
# 9. MAIN UPDATE
# ==========================================

func _physics_process(delta):

	if player == null or lily == null:
		return

	if is_talking:
		stop_lily()
		return

	if not player_passed_door:

		set_lily_state(LilyState.IDLE)
		stop_lily()
		return

	if guiding_player:

		run_to_safe_zone()
		return

	if lily_reached_safe_zone:

		check_player_safe_zone()
		return

	if not hunter_detected or hunter_disappeared:

		follow_player(delta)


# ==========================================
# 10. CHANGE LILY STATE
# ==========================================

func set_lily_state(new_state: int):

	lily.call("change_state", new_state)


# ==========================================
# 11. STOP LILY
# ==========================================

func stop_lily():

	lily.velocity = Vector3.ZERO
	lily.move_and_slide()


# ==========================================
# 12. PLAYER ENTERS THROUGH THE DOOR
# ==========================================

func _on_door_body_entered(body):

	if body != player:
		return

	if player_passed_door:
		return

	player_passed_door = true

	print("Player entered through the door!")

	set_lily_state(LilyState.WALK)


# ==========================================
# 13. FOLLOW THE PLAYER
# ==========================================

func follow_player(delta):

	var distance = Vector2(
		lily.global_position.x - player.global_position.x,
		lily.global_position.z - player.global_position.z
	).length()

	var player_speed = Vector2(
		player.velocity.x,
		player.velocity.z
	).length()

	if player_speed <= movement_threshold and distance <= stop_distance:

		stationary_timer += delta

	else:

		stationary_timer = 0.0

	if stationary_timer >= stuck_time and dialogue_count < max_dialogues:

		give_hint()
		return

	if distance <= stop_distance:

		stop_lily()
		set_lily_state(LilyState.IDLE)
		return

	set_lily_state(LilyState.WALK)

	navigation_agent.target_position = player.global_position

	move_lily_toward_target(walk_speed)


# ==========================================
# 14. HUNTER SPOTS THE PLAYER
# ==========================================

func _on_hunter_sight_body_entered(body):

	if body != player:
		return

	if not player_passed_door:
		return

	if hunter_detected or hunter_disappeared:
		return

	hunter_detected = true

	print("Hunter spotted the player!")

	select_random_safe_zone()

	if selected_safe_zone == null:
		return

	guiding_player = true

	set_lily_state(LilyState.RUN)

	if dialogue != null:

		dialogue.call(
			"show_hint",
			"Quick! Follow me! We need to hide!"
		)

	print("Lily is running to safety.")


# ==========================================
# 15. SELECT RANDOM SAFE ZONE
# ==========================================

func select_random_safe_zone():

	var available_zones: Array[Area3D] = []

	for zone in safe_zones:

		if zone != null:
			available_zones.append(zone)

	if available_zones.is_empty():

		push_error("No safe zones available!")
		return

	var random_index = randi_range(
		0,
		available_zones.size() - 1
	)

	selected_safe_zone = available_zones[random_index]

	print("Selected safe zone: ", selected_safe_zone.name)


# ==========================================
# 16. CHECK IF A BODY IS IN THE SAFE ZONE
# ==========================================

func is_body_in_safe_zone(body: CharacterBody3D) -> bool:

	if selected_safe_zone == null:
		return false

	# First check actual Area3D overlap.
	if selected_safe_zone.overlaps_body(body):
		return true

	# Fallback: check distance to the zone center.
	var distance = Vector2(
		body.global_position.x - selected_safe_zone.global_position.x,
		body.global_position.z - selected_safe_zone.global_position.z
	).length()

	return distance <= safe_zone_distance


# ==========================================
# 17. LILY RUNS TO SAFE ZONE
# ==========================================

func run_to_safe_zone():

	if selected_safe_zone == null:
		return

	# Check if Lily reached the safe zone.
	if is_body_in_safe_zone(lily):

		lily_reached_safe_zone = true
		guiding_player = false

		# IMPORTANT: Hide the "Follow me!" dialogue.
		if dialogue != null:
			dialogue.call("hide_message")

		stop_lily()
		set_lily_state(LilyState.IDLE)

		print("Lily reached the safe zone!")
		print("Follow me dialogue disappeared.")
		print("Lily is waiting for the player.")

		return

	# Keep running toward the selected zone.
	set_lily_state(LilyState.RUN)

	navigation_agent.target_position = selected_safe_zone.global_position

	move_lily_toward_target(run_speed)


# ==========================================
# 18. CHECK IF PLAYER REACHED SAFE ZONE
# ==========================================

func check_player_safe_zone():

	if selected_safe_zone == null:
		return

	if safe_zone_sequence_started:
		return

	if is_body_in_safe_zone(player):

		player_reached_safe_zone = true
		safe_zone_sequence_started = true

		print("Player reached the safe zone!")
		print("Hunter will disappear in 3 seconds.")

		remove_hunter_after_delay()


# ==========================================
# 19. HUNTER DISAPPEARS AFTER 3 SECONDS
# ==========================================

func remove_hunter_after_delay():

	await get_tree().create_timer(3.0).timeout

	if hunter != null:

		hunter.hide()
		hunter.set_process(false)
		hunter.set_physics_process(false)

	if hunter_sight_area != null:

		hunter_sight_area.set_deferred(
			"monitoring",
			false
		)

	hunter_disappeared = true

	player.set_meta("is_safe", false)

	print("Hunter disappeared!")

	# Reset safe-zone flags.
	lily_reached_safe_zone = false
	player_reached_safe_zone = false
	guiding_player = false
	safe_zone_sequence_started = false
	selected_safe_zone = null

	# Lily follows the player again.
	set_lily_state(LilyState.WALK)

	print("Lily is following the player again.")


# ==========================================
# 20. GIVE HINT OR TELL A STORY
# ==========================================

func give_hint():

	if is_talking:
		return

	is_talking = true

	dialogue_count += 1
	stationary_timer = 0.0

	var message = ""

	if dialogue_count % 3 == 0:

		var story_index = int(
			(dialogue_count / 3 - 1) % stories.size()
		)

		message = stories[story_index]

		print("Lily is telling a story.")

	else:

		var hint_index = (dialogue_count - 1) % hints.size()

		message = hints[hint_index]

		print("Lily is giving a hint.")

	stop_lily()

	set_lily_state(LilyState.FLOAT)

	if dialogue != null:

		dialogue.call(
			"show_hint",
			message
		)

	await get_tree().create_timer(dialogue_duration).timeout

	if dialogue != null:

		dialogue.call("hide_message")

	is_talking = false
	stationary_timer = 0.0

	var distance = Vector2(
		lily.global_position.x - player.global_position.x,
		lily.global_position.z - player.global_position.z
	).length()

	if distance <= stop_distance:

		set_lily_state(LilyState.IDLE)

	else:

		set_lily_state(LilyState.WALK)

	print("Lily finished speaking.")


# ==========================================
# 21. NAVIGATION MOVEMENT
# ==========================================

func move_lily_toward_target(speed):

	var next_position = navigation_agent.get_next_path_position()

	var direction = next_position - lily.global_position

	# Keep movement horizontal.
	direction.y = 0

	if direction.length() > 0.05:

		direction = direction.normalized()

		lily.velocity.x = direction.x * speed
		lily.velocity.z = direction.z * speed

		# Model faces opposite its local forward direction.
		lily.look_at(
			lily.global_position - direction,
			Vector3.UP
		)

	else:

		lily.velocity.x = 0
		lily.velocity.z = 0

	lily.move_and_slide()
