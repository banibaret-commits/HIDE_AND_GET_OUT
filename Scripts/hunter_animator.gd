class_name HunterAnimator
extends Node

@export var anim_player: AnimationPlayer

const ANIM_IDLE = "Idle"
const ANIM_WALK = "Walking"
const ANIM_CHASE = "Running"
const ANIM_ATTACK = "StealthAssassination"


func _ready() -> void:
	if anim_player == null and get_parent() != null:
		anim_player = get_parent().find_child(
			"AnimationPlayer",
			true,
			false
		) as AnimationPlayer


func play_idle() -> void:
	_play_if_not_playing(ANIM_IDLE)

func play_walk() -> void:
	_play_if_not_playing(ANIM_WALK)

func play_chase() -> void:
	_play_if_not_playing(ANIM_CHASE)

func play_attack() -> void:

	if anim_player and anim_player.has_animation(ANIM_ATTACK):
		anim_player.play(ANIM_ATTACK)

func _play_if_not_playing(anim_name: String) -> void:
	if not anim_player:
		return
	if anim_player.has_animation(anim_name) and anim_player.current_animation != anim_name:
		anim_player.play(anim_name, 0.2)
