@tool
extends EditorPlugin
## Adds the Social autoload, the one global the system needs.

const AUTOLOAD := "Social"

func _enable_plugin() -> void:
	add_autoload_singleton(AUTOLOAD, "res://addons/npc_minds/core/social.gd")

func _disable_plugin() -> void:
	remove_autoload_singleton(AUTOLOAD)
