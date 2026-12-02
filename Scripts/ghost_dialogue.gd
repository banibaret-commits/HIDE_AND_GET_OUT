
extends CanvasLayer

@onready var hint_label: Label = $Control/Panel/VBoxContainer/HintLabel
@onready var speaker_label: Label = $Control/Panel/VBoxContainer/SpeakerLabel

func _ready():
	hide_message()

func show_hint(message: String):
	speaker_label.text = "Lily:"
	hint_label.text = message
	visible = true

func hide_message():
	visible = false
