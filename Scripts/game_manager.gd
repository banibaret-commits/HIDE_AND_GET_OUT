extends Node

const HUNTER_SCRIPT := preload("res://Scripts/hunter.gd")

var _configuration_queued: bool = false


func _ready() -> void:
	get_tree().scene_changed.connect(_on_scene_changed)
	get_tree().node_added.connect(_on_node_added)
	_queue_scene_configuration()


func _on_scene_changed(_scene: Node) -> void:
	_queue_scene_configuration()


func _on_node_added(node: Node) -> void:
	var scene := get_tree().current_scene
	if scene == null or (node != scene and not scene.is_ancestor_of(node)):
		return

	if node is CharacterBody3D or node is Area3D or node is Marker3D:
		_queue_scene_configuration()


func _queue_scene_configuration() -> void:
	if _configuration_queued:
		return

	_configuration_queued = true
	call_deferred("_configure_current_scene")


func _configure_current_scene() -> void:
	_configuration_queued = false
	var scene := get_tree().current_scene
	if scene == null:
		return

	var players := _find_players(scene)
	var safe_zones := _find_safe_zones(scene)
	var waypoints := _find_waypoints(scene)

	for node in _nodes_in_group(scene, "hunters"):
		if node.get_script() != HUNTER_SCRIPT:
			continue

		var hunter := node as CharacterBody3D
		if hunter == null:
			continue

		var player := _nearest_player(hunter, players)
		var safe_zone: Area3D = safe_zones.front() if not safe_zones.is_empty() else null
		hunter.call("configure_for_game", player, safe_zone, waypoints)


func _find_players(scene: Node) -> Array[Node3D]:
	var players: Array[Node3D] = []
	for node in _nodes_in_group(scene, "players"):
		if node is Node3D:
			players.append(node as Node3D)

	if players.is_empty():
		var player := scene.find_child("Player", true, false)
		if player is Node3D:
			players.append(player as Node3D)
			player.add_to_group("players")

	return players


func _find_safe_zones(scene: Node) -> Array[Area3D]:
	var safe_zones: Array[Area3D] = []
	for node in _nodes_in_group(scene, "safe_zones"):
		if node is Area3D:
			safe_zones.append(node as Area3D)

	if safe_zones.is_empty():
		var safe_zone := scene.find_child("SafeZone", true, false)
		if safe_zone is Area3D:
			safe_zones.append(safe_zone as Area3D)
			safe_zone.add_to_group("safe_zones")

	return safe_zones


func _find_waypoints(scene: Node) -> Array[Marker3D]:
	var waypoints: Array[Marker3D] = []
	for node in scene.find_children("*", "Marker3D", true, false):
		var marker := node as Marker3D
		var parent := marker.get_parent()
		if marker.is_in_group("hunter_waypoints") or parent is NavigationRegion3D or parent.name == "Waypoints":
			waypoints.append(marker)
	return waypoints


func _nodes_in_group(scene: Node, group_name: String) -> Array[Node]:
	var nodes: Array[Node] = []
	for node in get_tree().get_nodes_in_group(group_name):
		if node == scene or scene.is_ancestor_of(node):
			nodes.append(node)
	return nodes


func _nearest_player(hunter: Node3D, players: Array[Node3D]) -> Node3D:
	var nearest: Node3D
	var nearest_distance := INF
	for player in players:
		var distance := hunter.global_position.distance_squared_to(player.global_position)
		if distance < nearest_distance:
			nearest = player
			nearest_distance = distance
	return nearest
