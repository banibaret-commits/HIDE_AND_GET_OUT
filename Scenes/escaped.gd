
extends Node3D

@onready var message_label: Label3D = $WelcomeSign/Message

const MESSAGES: Array[String] = [
	"CONGRATULATIONS!\n\nYou are among the few who escaped the Hunter.",
	"",
	"You thought it was over?\n\nYou were only escaping the beginning...",
	"",
	"Beyond these trees lies a forest\nwhere things far worse than the Hunter roam.",
	"",
	"They have been waiting for you.",
	"",
	"GOOD LUCK ESCAPING."
]


func _ready() -> void:
	message_label.text = ""
	message_label.visible = true

	await get_tree().create_timer(2.0).timeout

	for i in range(MESSAGES.size()):
		if MESSAGES[i].is_empty():
			await get_tree().create_timer(1.8).timeout
			continue

		await _type_message(MESSAGES[i])

		if i < MESSAGES.size() - 1:
			await get_tree().create_timer(3.0).timeout

	# Leave the final warning visible.
	await get_tree().create_timer(2.0).timeout


func _type_message(message: String) -> void:
	message_label.text = ""

	for i in range(message.length()):
		message_label.text += message.substr(i, 1)
		await get_tree().create_timer(0.055).timeout
