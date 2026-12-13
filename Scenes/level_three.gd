
extends Node3D

enum LilyState {
	IDLE,
	WALK,
	RUN,
	FLOAT
}

@export_group("Characters")
@export var player: CharacterBody3D
@export var lily: CharacterBody3D

@export_group("Dialogue")
@export var dialogue: CanvasLayer
@export var dialogue_duration: float = 6.0
@export var story_min_time: float = 45.0
@export var story_max_time: float = 75.0

@export_group("Relationship")
@export var follow_distance: float = 1.5
@export var follow_speed: float = 1.8
@export var interaction_distance: float = 2.5

var navigation_agent: NavigationAgent3D

var is_talking: bool = false
var dialogue_timer: float = 0.0
var story_timer: float = 0.0
var next_story_time: float = 60.0

var available_hints: Array[String] = []
var selected_hints: Array[String] = []
var hint_count: int = 0

const PLANET_HINTS: Array[String] = [
	"The smallest sibling races around the Sun, yet its rotation makes one solar day last longer than its year.",
	"A world named for a goddess of beauty turns against the direction followed by most of its planetary siblings.",
	"Look for the only known world whose surface holds liquid oceans and whose atmosphere helps protect life.",
	"A rusty world carries scars of ancient water and shelters a mountain taller than any found on Earth.",
	"A giant without a solid surface guards a storm that has endured for centuries. Its rapid spin gives it a bulging waist.",
	"Countless fragments of ice and stone form a magnificent ring system around a world less dense than water."
]

const LILY_STORIES: Array[String] = [
	"I used to collect little things I found in the forest. I wonder where they are now.",
	"I once got lost during a camping trip. It was quite an adventure!",
	"I always wanted to become a detective. I loved solving mysteries.",
	"Do you think the stars are lonely? They look so far away from everyone.",
	"I wonder what it would be like to visit another planet. Would it feel like home?",
	"Sometimes I imagine the Moon following me wherever I go. It never seems to get tired!"
]


func _ready() -> void:
	randomize()

	if player == null:
		player = get_node_or_null("Player") as CharacterBody3D

	if lily == null:
		lily = get_node_or_null("Ghost_Lily") as CharacterBody3D

	if dialogue == null:
		dialogue = get_node_or_null("GhostDialogue") as CanvasLayer

	if player == null or lily == null:
		push_error("Assign Player and Ghost_Lily in Level Three.")
		return

	if dialogue == null:
		push_error("GhostDialogue scene is missing or is not a CanvasLayer.")
		return

	navigation_agent = lily.get_node_or_null(
		"NavigationAgent3D"
	) as NavigationAgent3D

	if navigation_agent == null:
		push_error("Ghost_Lily needs a NavigationAgent3D child.")
		return

	_prepare_hints()

	next_story_time = randf_range(
		story_min_time,
		story_max_time
	)

	_set_lily_state(LilyState.IDLE)
	_hide_dialogue()


func _physics_process(_delta: float) -> void:
	if player == null or lily == null:
		return

	_update_lily_following()


func _process(delta: float) -> void:
	if is_talking:
		dialogue_timer -= delta

		if dialogue_timer <= 0.0:
			_hide_dialogue()

	if not is_talking:
		story_timer += delta

		if story_timer >= next_story_time:
			story_timer = 0.0
			next_story_time = randf_range(
				story_min_time,
				story_max_time
			)

			_show_dialogue(
				LILY_STORIES.pick_random(),
				dialogue_duration
			)


func _unhandled_input(event: InputEvent) -> void:
	if player == null or lily == null:
		return

	if event.is_action_pressed("interact"):
		if _distance_to_lily() <= interaction_distance:
			_give_planet_hint()
			get_viewport().set_input_as_handled()


# --------------------------------------------------
# LILY FOLLOWS THE PLAYER
# --------------------------------------------------

func _update_lily_following() -> void:
	if is_talking:
		_stop_lily()
		return

	var target_position := (
		player.global_position
		- player.global_transform.basis.z * follow_distance
	)

	target_position.y = lily.global_position.y

	var distance := _xz_distance(
		lily.global_position,
		target_position
	)

	if distance <= follow_distance:
		_stop_lily()
		_set_lily_state(LilyState.IDLE)
		return

	navigation_agent.target_position = target_position

	var next_position := navigation_agent.get_next_path_position()
	var direction := next_position - lily.global_position
	direction.y = 0.0

	if direction.length() <= 0.05:
		_stop_lily()
		return

	direction = direction.normalized()

	lily.velocity.x = direction.x * follow_speed
	lily.velocity.z = direction.z * follow_speed

	lily.look_at(
		lily.global_position - direction,
		Vector3.UP
	)

	_set_lily_state(LilyState.WALK)
	lily.move_and_slide()


func _stop_lily() -> void:
	lily.velocity.x = 0.0
	lily.velocity.z = 0.0
	lily.move_and_slide()


func _set_lily_state(state: int) -> void:
	if lily != null and lily.has_method("change_state"):
		lily.call("change_state", state)


func _distance_to_lily() -> float:
	return player.global_position.distance_to(
		lily.global_position
	)


func _xz_distance(first: Vector3, second: Vector3) -> float:
	return Vector2(
		first.x - second.x,
		first.z - second.z
	).length()


# --------------------------------------------------
# RANDOM PLANETARY HINTS
# --------------------------------------------------

func _prepare_hints() -> void:
	available_hints = PLANET_HINTS.duplicate()
	available_hints.shuffle()

	selected_hints.clear()

	for i in range(3):
		selected_hints.append(
			available_hints.pop_back()
		)


func _give_planet_hint() -> void:
	if hint_count >= selected_hints.size():
		_show_dialogue(
			"I've already shared all three clues with you. Think carefully about the planets!",
			dialogue_duration
		)
		return

	var hint := selected_hints[hint_count]
	hint_count += 1

	_show_dialogue(
		"Here's something I noticed about the planets... " + hint,
		dialogue_duration
	)


# --------------------------------------------------
# EXISTING GHOST DIALOGUE SCENE
# --------------------------------------------------

func _show_dialogue(message: String, duration: float) -> void:
	if dialogue == null:
		return

	if is_talking:
		dialogue.call("hide_message")

	is_talking = true
	dialogue_timer = duration

	_set_lily_state(LilyState.FLOAT)

	if dialogue.has_method("show_hint"):
		dialogue.call("show_hint", message)
	else:
		push_warning(
			"GhostDialogue needs a show_hint(message) method."
		)


func _hide_dialogue() -> void:
	is_talking = false
	dialogue_timer = 0.0

	if dialogue != null and dialogue.has_method("hide_message"):
		dialogue.call("hide_message")

	if lily != null:
		_set_lily_state(LilyState.IDLE)
