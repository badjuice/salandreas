class_name Wanted
extends Node
## The wanted level, GTA San Andreas style. Crimes add "heat"; heat over a threshold is a
## star (PlayerStats.wanted, shown on the HUD). While wanted, police on foot come for the
## player: at one star they try to arrest (BUSTED if one gets hold of you on foot), from two
## stars they shoot. Each level wears off on a timer (DECAY, longer the higher it is) counted
## from the last crime: when it runs out a star goes, and the next one starts counting. Out of
## every cop's sight it runs twice as fast; the stars flash while they're searching for you.
##   Wanted.report(kind, at)    from wherever a crime happens (pedestrian.gd, gunplay.gd...)

signal busted

const HEAT := {
	"kill": 70.0,           # killing someone: a star on its own
	"kill_cop": 170.0,
	"assault": 15.0,        # hurting someone (punch, bullet, car)
	"assault_cop": 60.0,
	"gunfire": 25.0,        # shooting with a cop near
	"carjack": 30.0,
}
const LEVELS := [0.0, 50.0, 150.0, 320.0, 600.0, 1000.0]   # heat for 0..5 stars
const COPS_AT := [0, 2, 4, 6, 8, 8]                       # police chasing at each level
const WITNESS := 40.0          # a cop this close sees a crime: it counts double
const GUNFIRE_HEARD := 30.0    # shots fired within this of a cop
const DECAY := [0.0, 20.0, 30.0, 45.0, 60.0, 90.0]   # seconds a star lasts, by level
const UNSEEN_RATE := 2.0       # the timer runs this much faster out of the police's sight
const SPAWN_MIN := 35.0
const SPAWN_MAX := 70.0
const COP_DESPAWN := 150.0

static var instance: Wanted

var player: Player
var traffic: TrafficManager
var heat := 0.0
var searching := false         # no cop sees the player right now (stars flash)
var unseen := 0.0              # seconds out of sight (for the HUD / tests)
var timer := 0.0               # time left on the current star
var cops: Array[Police] = []

var _rng := RandomNumberGenerator.new()
var _tick := 0.0
var _busting := false


func setup(p: Player, t: TrafficManager) -> void:
	instance = self
	player = p
	traffic = t
	_rng.seed = 4410
	player.stats.wanted_changed.connect(_on_level_set)
	player.carjacked.connect(func(_v: Vehicle, _who: Node) -> void: report("carjack", player.global_position))


func _exit_tree() -> void:
	if instance == self:
		instance = null


## A crime at `at`. Kinds in HEAT; cops near it make it worse.
static func report(kind: String, at: Vector3) -> void:
	if instance == null or instance.player == null or instance.player.stats.is_dead():
		return
	instance._add(kind, at)


func _add(kind: String, at: Vector3) -> void:
	var h: float = HEAT.get(kind, 0.0)
	if kind == "gunfire":
		# shooting near a cop is one star at most on its own (GTA)
		if _nearest_cop(at) > GUNFIRE_HEARD or heat >= LEVELS[1]:
			return
		h = minf(h, LEVELS[1] - heat)
	elif _nearest_cop(at) < WITNESS:
		h *= 2.0
	heat += h
	var lvl := level_for(heat)
	if lvl > player.stats.wanted:
		_set_level(lvl)
	if lvl > 0:
		unseen = 0.0
		searching = false
		timer = DECAY[mini(player.stats.wanted, DECAY.size() - 1)]     # a new crime: the clock starts again


static func level_for(h: float) -> int:
	var lvl := 0
	for i in LEVELS.size():
		if h >= LEVELS[i]:
			lvl = i
	return lvl


func level() -> int:
	return player.stats.wanted if player else 0


func _set_level(lvl: int) -> void:
	player.stats.set_wanted(lvl)


## The level changed from elsewhere too (dev menu cheats): keep the heat in step.
func _on_level_set(lvl: int) -> void:
	if level_for(heat) != lvl:
		heat = LEVELS[clampi(lvl, 0, LEVELS.size() - 1)]
	timer = DECAY[clampi(lvl, 0, DECAY.size() - 1)]
	if lvl == 0:
		searching = false
		unseen = 0.0
		for c in cops:
			if is_instance_valid(c):
				c.stand_down()


func _physics_process(delta: float) -> void:
	if player == null:
		return
	_tick -= delta
	if _tick > 0.0:
		return
	var dt := 0.25 - _tick
	_tick = 0.25
	# drop the freed ones (a typed lambda can't even be handed a freed cop: the filter errored)
	var alive: Array[Police] = []
	for c in cops:
		if is_instance_valid(c):
			alive.append(c)
	cops = alive
	var lvl := level()
	if lvl <= 0 or player.stats.is_dead():
		_cull(true)
		return
	# who's chasing: all police near enough, plus fresh ones out of sight up to the count
	var seen := false
	var chasing := 0
	for c in get_tree().get_nodes_in_group("police"):
		var cop := c as Police
		if cop == null or cop.is_down():
			continue
		var d := cop.global_position.distance_to(player.global_position)
		if d < COP_DESPAWN:
			if not cop.chasing:
				cop.start_chase(player)
			if not cops.has(cop):
				cops.append(cop)
			chasing += 1
			if d < 80.0 and cop.sees(player):
				seen = true
	_cull(false)
	if chasing < COPS_AT[lvl]:
		_spawn_cop()
	# the star wears off on its timer, faster out of sight
	searching = not seen
	unseen = 0.0 if seen else unseen + dt
	timer -= dt * (1.0 if seen else UNSEEN_RATE)
	if timer <= 0.0:
		heat = LEVELS[lvl - 1]
		_set_level(lvl - 1)       # (restarts the timer for the level below)


## Cops far away (or all of them when no longer wanted, once out of view) are let go.
func _cull(all: bool) -> void:
	for c: Police in cops.duplicate():
		if not is_instance_valid(c):
			continue
		var d := c.global_position.distance_to(player.global_position)
		if d > COP_DESPAWN or (all and d > 60.0):
			if c.is_down():
				continue
			cops.erase(c)
			c.queue_free()


func _spawn_cop() -> void:
	if traffic == null or traffic.graph == null:
		return
	var c := traffic._pick_spot(player.global_position, SPAWN_MIN, SPAWN_MAX, false)
	if c.is_empty():
		return
	var cop := Police.create_cop(_rng)
	traffic.add_child(cop)
	cop.place_on_road(traffic.graph, c[0], c[1], 1)
	cop.global_position += Vector3.UP * 0.3
	cop.reset_physics_interpolation()
	cop.start_chase(player)
	cops.append(cop)


func _nearest_cop(at: Vector3) -> float:
	var best := INF
	for c in get_tree().get_nodes_in_group("police"):
		var cop := c as Police
		if cop and not cop.is_down():
			best = minf(best, cop.global_position.distance_to(at))
	return best


## A cop got hold of the player at one star (on foot).
func arrest() -> void:
	if _busting or player.stats.is_dead():
		return
	_busting = true
	busted.emit()


## After the BUSTED screen: clean slate.
func cleared() -> void:
	_busting = false
	heat = 0.0
	_set_level(0)
	_cull(true)
