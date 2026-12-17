class_name TrafficManager
extends Node3D
## Keeps the streets alive around the player, GTA-style: a few cars driving the road network
## and people walking the sidewalks, spawned out of sight in a ring around the player and
## removed once far behind. People at fixed spots (the quay, the stadium stand) are placed
## once from the world's PedSpots markers.
## Cars the player has taken (or emptied) stop being traffic: they stay as normal vehicles
## and are only cleared when far away.

const CAR_MODELS := ["nakato_dynamo", "nakato_aluguer", "nakato_hilo", "nakato_hilo", "duna_cruiser", "nakato_aluguer",
	"nakato_dynamo", "nakato_aluguer", "nakato_hilo", "nakato_hilo", "duna_cruiser", "nakato_aluguer", "ferrarghini"]
const CAR_SPAWN_MIN := 70.0
const CAR_SPAWN_MAX := 150.0
const CAR_DESPAWN := 190.0
const PED_SPAWN_MIN := 30.0
const PED_SPAWN_MAX := 85.0
const PED_DESPAWN := 120.0
const COP_SHARE := 0.1          # of the people spawned on the streets

@export var max_cars := 8
@export var max_peds := 16
@export var enabled := true

## Test and capture scripts (a SceneTree script as the main loop) get empty streets unless
## they set this first, so the older tests see the world they were written for.
static var in_scripts := false

var graph: RoadGraph
var focus: Node3D
var vehicles_root: Node3D
var sea_level := 0.0
var cars: Array[Vehicle] = []
var peds: Array[Pedestrian] = []

var _rng := RandomNumberGenerator.new()
var _check := 0.0


func setup(world: Node3D, player: Node3D, vehicles: Node3D, sea: float) -> void:
	graph = world.get_node_or_null("RoadGraph") as RoadGraph
	focus = player
	vehicles_root = vehicles
	sea_level = sea
	_rng.seed = 20141
	if get_tree().get_script() != null and not in_scripts:
		enabled = false
		return
	var spots := world.get_node_or_null("PedSpots")
	if spots:
		for mk: Marker3D in spots.get_children():
			var p := Pedestrian.create(_rng)
			add_child(p)
			p.place_at(mk.global_transform, String(mk.get_meta("pose", "stand")))
			p.set_meta("static", true)


func _physics_process(delta: float) -> void:
	if graph == null or focus == null or not enabled:
		return
	_check -= delta
	if _check > 0.0:
		return
	_check = 0.4
	var at := focus.global_position
	_cull(at)
	# one spawn of each kind per check at most: they trickle in rather than pop up together
	if _live_cars() < max_cars:
		_spawn_car(at)
	if peds.size() < max_peds:
		_spawn_ped(at)


func _live_cars() -> int:
	var n := 0
	for v in cars:
		if is_instance_valid(v) and v.is_npc_driven():
			n += 1
	return n


func _cull(at: Vector3) -> void:
	for i in range(cars.size() - 1, -1, -1):
		var v := cars[i]
		if not is_instance_valid(v):
			cars.remove_at(i)
			continue
		var d := v.global_position.distance_to(at)
		var ours: bool = v.driver != null and not v.is_npc_driven()
		if d > CAR_DESPAWN and not ours:
			if v.driver is Pedestrian:
				(v.driver as Node).queue_free()
			v.queue_free()
			cars.remove_at(i)
	for i in range(peds.size() - 1, -1, -1):
		var p := peds[i]
		if not is_instance_valid(p):
			peds.remove_at(i)
			continue
		if p.mode != Pedestrian.Mode.DRIVE and p.global_position.distance_to(at) > PED_DESPAWN:
			p.queue_free()
			peds.remove_at(i)


## A road point in the ring around `at`, out of the camera's view where possible.
func _pick_spot(at: Vector3, r_min: float, r_max: float, drivable: bool) -> Array:
	var cands := graph.points_between(at, r_min, r_max)
	if drivable:
		cands = cands.filter(func(c: Array) -> bool: return graph.is_drivable(c[0]))
	if cands.is_empty():
		return []
	var cam := get_viewport().get_camera_3d()
	for _i in 12:
		var c: Array = cands[_rng.randi() % cands.size()]
		var r: int = c[0]
		if drivable and not graph.is_drivable(r):
			continue
		if not drivable and graph.kinds[r] == RoadGraph.Kind.RING and graph.sidewalks[r] <= 0.0:
			continue
		var p := graph.lane_point(r, c[1], 1, 0.0)
		if p.y < sea_level + 0.3:
			continue
		if cam and p.distance_to(at) < 110.0 and not cam.is_position_behind(p):
			# in front of the camera and close: someone would see it appear
			var to := (p - cam.global_position).normalized()
			if to.dot(-cam.global_basis.z) > 0.55:
				continue
		return c
	return []


func _spawn_car(at: Vector3) -> void:
	var c := _pick_spot(at, CAR_SPAWN_MIN, CAR_SPAWN_MAX, true)
	if c.is_empty():
		return
	var r: int = c[0]
	var s: float = clampf(c[1], 4.0, maxf(4.0, graph.length(r) - 4.0))
	var dir := 1 if _rng.randf() < 0.5 else -1
	if not graph.allowed(r, dir):
		dir = -dir
	var lane := graph.lane_offset(r)
	var p := graph.lane_point(r, s, dir, lane)
	var t := graph.tangent(r, s, dir)
	# room for a car (nothing parked or driving there)
	var q := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3.0, 2.0, 8.0)
	q.shape = box
	q.transform = Transform3D(Basis(Vector3.UP, atan2(-t.x, -t.z)), p + Vector3.UP * 1.3)
	q.collision_mask = 2 | 4 | 32
	if not get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty():
		return
	var id: String = CAR_MODELS[_rng.randi() % CAR_MODELS.size()]
	var path := VehicleCatalog.scene_path(id)
	if not ResourceLoader.exists(path):
		return
	var v: Vehicle = (load(path) as PackedScene).instantiate()
	var colors: Array = VehicleCatalog.spec(id).get("colors", [Color.WHITE])
	v.paint = colors[_rng.randi() % colors.size()]
	v.sea_level = sea_level
	v.set_meta("traffic", true)
	v.add_to_group("vehicles", true)
	vehicles_root.add_child(v)
	v.global_transform = Transform3D(Basis(Vector3.UP, atan2(-t.x, -t.z)), p + Vector3.UP * 0.35)
	v.reset_physics_interpolation()
	v.linear_velocity = t * 6.0
	var body := Pedestrian.create(_rng)
	body.mode = Pedestrian.Mode.DRIVE
	v.seat().add_child(body)
	body._shape.disabled = true
	body.reset_physics_interpolation()
	peds.append(body)
	var ai := TrafficDriver.new()
	ai.name = "TrafficDriver"
	ai.home = self
	v.add_child(ai)
	ai.setup(v, body, graph, r, s, dir, _rng)
	cars.append(v)


func _spawn_ped(at: Vector3) -> void:
	var c := _pick_spot(at, PED_SPAWN_MIN, PED_SPAWN_MAX, false)
	if c.is_empty():
		return
	var r: int = c[0]
	# people keep to streets with sidewalks, mostly
	if graph.sidewalks[r] <= 0.0 and _rng.randf() < 0.75:
		return
	# now and then a police officer on the beat
	var p: Pedestrian = Police.create_cop(_rng) if _rng.randf() < COP_SHARE else Pedestrian.create(_rng)
	add_child(p)
	p.place_on_road(graph, r, c[1], 1 if _rng.randf() < 0.5 else -1)
	p.global_position += Vector3.UP * 0.3
	p.reset_physics_interpolation()
	peds.append(p)
