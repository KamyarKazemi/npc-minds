extends Node3D
## A small square with six people in it and nobody to play. Pick who does what to whom, press Do it,
## and watch. A wall runs through the square, so half of them won't see it: then the news goes round.
##
## This is all the code a scene needs: people, their relationships, and Social.report().

const NPC := preload("res://addons/npc_minds/body/npc.tscn")
## Where people like to stop.
const SPOTS := [Vector3(-5.5, 0, -1), Vector3(-2, 0, -2.8), Vector3(-4, 0, 4), Vector3(-0.5, 0, 3.6), Vector3(1.8, 0, 5), Vector3(2, 0, -2.8), Vector3(5.5, 0, -0.5), Vector3(4.6, 0, 3.6)]

## name, trade?, place, colour, and what makes them who they are
const PEOPLE := [
	["Baker", true, Vector3(-3.2, 0, -6), Color(0.85, 0.7, 0.45), {"temper": 0.8, "pride": 0.8, "fearfulness": 0.15, "sociability": 0.6}],
	["Smith", true, Vector3(3.2, 0, -6), Color(0.35, 0.36, 0.4), {"temper": 0.3, "pride": 0.6, "credulity": 0.15, "sociability": 0.4}],
	["Mina", false, Vector3(2.4, 0, 0.5), Color(0.7, 0.3, 0.4), {"sociability": 0.95, "credulity": 0.85, "empathy": 0.8}],
	["Tariq", false, Vector3(-2.6, 0, -3.6), Color(0.25, 0.45, 0.65), {"sociability": 0.7, "forgiveness": 0.8}],
	["Yusuf", false, Vector3(-5, 0, 0.5), Color(0.4, 0.55, 0.35), {"fearfulness": 0.9, "temper": 0.1, "sociability": 0.6}],
	["Leila", false, Vector3(5, 0, -2), Color(0.6, 0.45, 0.7), {"temper": 0.6, "empathy": 0.9, "credulity": 0.5}],
]

var people := {}
var _pick: Array[OptionButton] = []

func _ready() -> void:
	_build_ground()
	for p in PEOPLE:
		_add(p)
	# who already means something to whom
	_mind("Mina").set_bond(people.Baker, {"affinity": 0.5, "trust": 0.6})
	_mind("Baker").set_bond(people.Mina, {"affinity": 0.5, "trust": 0.5})
	_mind("Leila").set_bond(people.Tariq, {"affinity": 0.4, "trust": 0.5})
	_build_controls()

func _add(p: Array) -> void:
	var n: NpcBody = NPC.instantiate()
	n.name = p[0]
	n.display_name = p[0]
	n.called_by_role = p[1]
	n.role = NpcBody.Role.KEEPER if p[1] else NpcBody.Role.WALKER
	n.body_color = p[3]
	n.random_seed = hash(p[0])
	n.position = p[2]
	n.rotation.y = PI if p[1] else 0.0
	for i in 5:
		n.waypoints.append(SPOTS[(hash(p[0]) + i * 3) % SPOTS.size()])
	add_child(n)
	for trait_name in p[4]:
		n.mind.set(trait_name, p[4][trait_name])
	people[p[0]] = n
	if n.keeps_post():
		_build_stall(p[2], p[3])

func _mind(who: String) -> NpcMind:
	return people[who].mind

## `who` does `what` to `whom`. This one line is the whole interface.
func do(who: String, what: String, whom: String) -> void:
	Social.report(what, people[who], people[whom])

func _build_ground() -> void:
	var region := NavigationRegion3D.new()
	var mesh := NavigationMesh.new()
	mesh.agent_radius = 0.5
	region.navigation_mesh = mesh
	add_child(region)
	var ground := CSGBox3D.new()
	ground.size = Vector3(80, 0.2, 80)
	ground.position.y = -0.1
	ground.use_collision = true
	var sand := StandardMaterial3D.new()
	sand.albedo_color = Color(0.62, 0.53, 0.4)
	ground.material = sand
	region.add_child(ground)
	var wall := CSGBox3D.new()
	wall.size = Vector3(0.4, 2.1, 8.6)
	wall.position = Vector3(0, 1.05, -3.2)
	wall.use_collision = true
	var clay := StandardMaterial3D.new()
	clay.albedo_color = Color(0.72, 0.5, 0.36)
	wall.material = clay
	add_child(wall)
	# the ground on both sides of the wall, and the open side that joins them
	mesh.vertices = PackedVector3Array([Vector3(-7.5, 0, -7.5), Vector3(-0.8, 0, -7.5), Vector3(-0.8, 0, 2), Vector3(-7.5, 0, 2),
		Vector3(0.8, 0, -7.5), Vector3(7.5, 0, -7.5), Vector3(7.5, 0, 2), Vector3(0.8, 0, 2), Vector3(7.5, 0, 7.5), Vector3(-7.5, 0, 7.5)])
	mesh.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	mesh.add_polygon(PackedInt32Array([4, 5, 6, 7]))
	mesh.add_polygon(PackedInt32Array([3, 2, 7, 6, 8, 9]))
	region.navigation_mesh = mesh

func _build_stall(at: Vector3, color: Color) -> void:
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.42, 0.3, 0.2)
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = color
	_box(at + Vector3(0, 0.45, 0.75), Vector3(2.4, 0.9, 0.5), wood)
	for x in [-1.25, 1.25]:
		_box(at + Vector3(x, 1.2, 0.9), Vector3(0.1, 2.4, 0.1), wood)
		_box(at + Vector3(x, 1.35, -0.7), Vector3(0.1, 2.7, 0.1), wood)
	var awning := _box(at + Vector3(0, 2.55, 0.1), Vector3(2.9, 0.06, 2.1), cloth)
	awning.rotation.x = 0.18

func _box(at: Vector3, size: Vector3, material: Material) -> MeshInstance3D:
	var b := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	b.mesh = mesh
	b.position = at
	add_child(b)
	return b

func _build_controls() -> void:
	var bar := HBoxContainer.new()
	bar.position = Vector2(20, 20)
	var names := people.keys()
	var deeds := ["insult", "steal", "hit", "threaten", "gift", "help", "compliment", "apology"]
	for choices: Array in [names, deeds, names]:
		var b := OptionButton.new()
		for c in choices:
			b.add_item(c)
		bar.add_child(b)
		_pick.append(b)
	_pick[0].select(3)                               # Tariq
	_pick[1].select(1)                               # steals from
	var go := Button.new()
	go.text = "Do it"
	go.pressed.connect(func() -> void:
		var words := _pick.map(func(b: OptionButton) -> String: return b.get_item_text(b.selected))
		if words[0] != words[2]:
			do(words[0], words[1], words[2]))
	bar.add_child(go)
	var ui := CanvasLayer.new()
	ui.add_child(bar)
	add_child(ui)
