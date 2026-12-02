extends CharacterBody3D

# ==========================================
# 1. STATE MACHINE
# ==========================================

enum State {
	IDLE,
	WALK,
	RUN,
	FLOAT
}

# Start at -1 so IDLE animation plays on startup.
var current_state = -1


# ==========================================
# 2. ANIMATION NAMES
# ==========================================

@export var idle_animation: String = "Idle0"
@export var walk_animation: String = "Walking"
@export var run_animation: String = "Running"
@export var float_animation: String = "Floating"


# ==========================================
# 3. ANIMATION PLAYER
# ==========================================

@onready var animation_player: AnimationPlayer = $AuxScene/AnimationPlayer


# ==========================================
# 4. INITIALIZATION
# ==========================================

func _ready():

	change_state(State.IDLE)


# ==========================================
# 5. STATE MACHINE CONTROL
# ==========================================

func change_state(new_state: int):

	if current_state == new_state:
		return

	current_state = new_state

	print("Lily state changed to: ", State.keys()[current_state])

	match current_state:

		State.IDLE:
			play_animation(idle_animation)

		State.WALK:
			play_animation(walk_animation)

		State.RUN:
			play_animation(run_animation)

		State.FLOAT:
			play_animation(float_animation)


# ==========================================
# 6. ANIMATION CONTROL
# ==========================================

func play_animation(animation_name: String):

	if animation_player == null:
		return

	if animation_player.has_animation(animation_name):

		animation_player.play(animation_name)

	else:

		push_warning("Animation not found: " + animation_name)
