class_name Gunplay
extends Node
## The player's guns, GTA San Andreas style (free aim with the mouse):
##   RMB aims: the camera moves over the right shoulder and zooms in, a crosshair shows, the
##   body turns with the camera and only walks. LMB fires at the crosshair; without RMB it is
##   hip fire (the gun comes up for a moment, wider spread). R reloads; an empty clip reloads
##   by itself. The mouse wheel cycles through the weapons carried.
## A shot is a ray from the camera through the crosshair, then a second ray from the chest to
## that point (so cover in front of the gun stops it). It hurts anything with
## take_hit(damage, by, kind) (people: x3 in the head), shoves loose physics bodies and
## ragdolls, and leaves a hole (static things), a dust puff, sparks (vehicles) or blood.
## Effects: muzzle flash and light, a tracer, brass casings, recoil, the sound, and people
## nearby running away.
## Thrown weapons (grenade, molotov, bottle, calçada stone) use the same aim: hold LMB to wind
## up (up to a second: further), let go to throw along the crosshair, lofted a little.

signal fired(id: String)

const MASK := 1 | 4 | 8 | 16 | 32      # world, vehicles, props, ragdolls, pedestrians
const MAX_HOLES := 48
const MAX_CASINGS := 24
const HEADSHOT := 3.0
const RECOIL_BLOOM := 0.25     # how much each shot opens the spread (x the gun's own spread)
## The gun in the right hand, in DEF-hand.R space (measured in the UAL aim pose: the fingers
## along +Y, the back of the fist up +Z). Barrel along the fingers, sights up.
const HAND_BARREL := Vector3(0.03, 0.982, -0.184)
const HAND_UP := Vector3(-0.042, 0.186, 0.982)
const HAND_GRIP := Vector3(-0.01, 0.07, 0.022)

var player: Player
var aiming := false            # RMB held with a gun (the over-the-shoulder camera)
var aim_hold := 0.0            # hip fire: the gun stays up this long after a shot
var reloading := 0.0           # time left in a reload
var spread_now := 0.0          # degrees, the crosshair's ring
## A bullet hit a living person: "hit", "head" (a headshot) or "kill"/"head_kill" (it died).
## The crosshair shows a hit marker for it.
signal marker(kind: String)
var aim_point := Vector3.ZERO  # where the crosshair points (world)
var target_alive := false      # a living person under the crosshair (it turns red)
var shots := 0                 # total fired (tests)
var last_hit := {}             # the last thing hit (tests)
var charge := -1.0             # winding up a throw (seconds held), -1 when not
var thrown := 0                # total thrown (tests)
var last_thrown: Throwable     # (tests)

var _pivot: Node3D
var _gun: MeshInstance3D
var _gun_id := ""
var _cooldown := 0.0
var _recoil := 0.0
var _flash: MeshInstance3D
var _light: OmniLight3D
var _flash_t := 0.0
var _audio: AudioStreamPlayer3D
var _holes: Array[Node] = []
var _casings: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _hide_t := 0.0             # after a throw the hand is empty for a moment
var _rag_fire: CPUParticles3D  # the molotov's rag, lit while it's in hand


func setup(p: Player) -> void:
	player = p
	_rng.randomize()
	_audio = AudioStreamPlayer3D.new()
	_audio.name = "GunAudio"
	_audio.max_polyphony = 8
	_audio.unit_size = 14.0
	_audio.max_distance = 220.0
	player.add_child.call_deferred(_audio)


## Holding a gun or something to throw (not fists).
func is_armed() -> bool:
	return player != null and WeaponCatalog.is_held(player.stats.weapon)


## A melee weapon (the nightstick) in the hand: shown, but no aiming or firing.
func _melee_in_hand() -> bool:
	return player != null and WeaponCatalog.is_melee_weapon(player.stats.weapon)


func is_throwing() -> bool:
	return player != null and WeaponCatalog.is_thrown(player.stats.weapon)


func spec() -> Dictionary:
	return WeaponCatalog.get_spec(player.stats.weapon)


## Shown in the hand? (put away while swimming, climbing, driving, ragdolling...)
func _gun_visible() -> bool:
	return (is_armed() or _melee_in_hand()) and _hide_t <= 0.0 and player.state in [Player.State.GROUND, Player.State.AIR, Player.State.ROLL, Player.State.SLIDE,
		Player.State.VAULT, Player.State.PUNCH, Player.State.KICK]


## Every physics frame from the player. `trigger` is LMB held, `pressed` LMB this frame.
func tick(delta: float, trigger: bool, pressed: bool, reload_pressed: bool) -> void:
	_cooldown -= delta
	aim_hold -= delta
	_recoil = move_toward(_recoil, 0.0, delta * 6.0)
	_flash_t -= delta
	_hide_t -= delta
	if _flash:
		_flash.visible = _flash_t > 0.0
		_light.visible = _flash_t > 0.0
	_update_model()
	_update_casings(delta)
	if not is_armed():
		aiming = false
		reloading = 0.0
		charge = -1.0
		_hide_trajectory()
		return
	var st := player.stats
	var s := spec()
	if is_throwing():
		_tick_throw(delta, trigger, pressed)
		return
	_hide_trajectory()
	if reloading > 0.0:
		reloading -= delta
		if reloading <= 0.0:
			st.reload()
	elif reload_pressed and st.can_reload():
		_start_reload()
	# spread: steady and aimed is tight; walking, hip fire and the last shots open it up
	var base: float = s.spread
	var moving := player.horizontal_speed() > 0.5
	var want := base * (1.8 if not aiming else 1.0) * (1.3 if moving else 1.0) + _recoil * base * RECOIL_BLOOM
	spread_now = lerpf(spread_now, want, 1.0 - exp(-10.0 * delta))
	_update_aim_point()
	var want_fire := pressed or (trigger and bool(s.auto))
	if want_fire and _cooldown <= 0.0 and reloading <= 0.0 and player.camera_rig:
		if st.clip() > 0:
			_fire(s)
		elif pressed:
			_play("click")
			if st.can_reload():
				_start_reload()


## Hold to wind up, release to throw. The stance holds on while winding up.
func _tick_throw(delta: float, trigger: bool, pressed: bool) -> void:
	reloading = 0.0
	spread_now = lerpf(spread_now, 0.6, 1.0 - exp(-10.0 * delta))
	_update_aim_point()
	if _rag_fire:
		_rag_fire.emitting = _gun_id == "molotov" and _gun != null and _gun.is_visible_in_tree()
	# the arc it would fly, while aiming (RMB) or winding up
	if (charge >= 0.0 or player.lock_input) and _hide_t <= 0.0 and player.stats.reserve() > 0:
		_show_trajectory(clampf(maxf(charge, 0.0), 0.0, 1.0))
	else:
		_hide_trajectory()
	if charge < 0.0:
		if pressed and _cooldown <= 0.0 and _hide_t <= 0.0:
			charge = 0.0
			aim_hold = 0.5
		return
	aim_hold = 0.5
	if trigger:
		charge += delta
		return
	_throw(clampf(charge, 0.0, 1.0))
	charge = -1.0


# ------------------------------------------------------------- throw plan --
const ASSIST_ANGLE := 7.0       # degrees off the aim a target can be and still be locked on to
const ASSIST_MIN := 3.0         # m: closer targets aren't assisted
const TRAJ_STEP := 1.0 / 30.0   # s per point of the preview
const TRAJ_MAX := 150           # points (5 s)
var assist_target: Node3D = null      # what the throw is locked on to (tests, HUD)
var _traj: MeshInstance3D
var _traj_mesh: ImmediateMesh
var _ring: MeshInstance3D


## Where and how hard a throw at `power` (0..1) goes: {start, vel, target}. Lofted by the
## throwable's own amount (grenades high, stones flat); with a person or a vehicle near the
## aim (ASSIST_ANGLE) and in sight, it is aimed to land on them: turned towards them and thrown
## just hard enough (within the throwable's range), keeping the arc's shape.
func throw_plan(power: float) -> Dictionary:
	var s := spec()
	var cam := player.camera_rig.camera
	var dir := -cam.global_basis.z
	dir = (dir + Vector3.UP * (float(s.get("loft", 0.22)) * (1.0 - absf(dir.y)))).normalized()
	var range_v: Array = s.get("throw", [9.0, 20.0])
	var speed := lerpf(float(range_v[0]), float(range_v[1]), power)
	var from := muzzle_position()
	var start := from + Vector3(dir.x, 0, dir.z).normalized() * 0.35 + Vector3.UP * 0.1
	var carry := Vector3(player.velocity.x, 0.0, player.velocity.z)
	var target := _assist_target(cam)
	assist_target = target
	if target:
		var aim_at := _target_point(target)
		var flat := Vector3(aim_at.x - start.x, 0.0, aim_at.z - start.z)
		var d := flat.length()
		var h := aim_at.y - start.y
		# keep the launch angle, solve the speed: v² = g d² / (2 cos²θ (d tanθ - h))
		var th := asin(clampf(dir.y, -0.95, 0.95))
		var den := 2.0 * cos(th) * cos(th) * (d * tan(th) - h)
		if den > 0.01:
			var v := sqrt(_gravity() * d * d / den)
			v *= 1.0 + 0.004 * d                   # a little over for the air's drag
			if v <= float(range_v[1]) * 1.15:
				var fl := flat / d
				dir = (fl * cos(th) + Vector3.UP * sin(th)).normalized()
				speed = maxf(v, 2.0)
				start = from + fl * 0.35 + Vector3.UP * 0.1
				carry = Vector3.ZERO                  # aimed: the run-up is allowed for
			else:
				assist_target = null
		else:
			assist_target = null
	return {"start": start, "vel": dir * speed + carry, "target": assist_target}


func _gravity() -> float:
	return float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))


## A person (not down) or a vehicle (not a wreck) close to the camera's aim, in sight, within
## throwing range: the nearest to the aim line.
func _assist_target(cam: Camera3D) -> Node3D:
	var origin := cam.global_position
	var fwd := -cam.global_basis.z
	var best: Node3D = null
	var best_a := deg_to_rad(ASSIST_ANGLE)
	var reach := 45.0
	var cands: Array = []
	cands.append_array(get_tree().get_nodes_in_group("pedestrians"))
	cands.append_array(get_tree().get_nodes_in_group("vehicles"))
	for n in cands:
		var t := n as Node3D
		if t == null or not t.is_visible_in_tree() or t == player.vehicle:
			continue
		if t is Pedestrian and (t as Pedestrian).is_down():
			continue
		if t is Vehicle and (t as Vehicle).is_wrecked():
			continue
		var p := _target_point(t)
		var to := p - origin
		var dist := Vector3(p.x - player.global_position.x, 0, p.z - player.global_position.z).length()
		if dist < ASSIST_MIN or dist > reach:
			continue
		var a := fwd.angle_to(to)
		if a >= best_a:
			continue
		var q := PhysicsRayQueryParameters3D.create(origin, p, 1 | 4 | 8, [player.get_rid()])
		var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty() and hit.collider != t and (hit.position as Vector3).distance_to(p) > 1.5:
			continue
		best = t
		best_a = a
	return best


## Where to land a throw on a target: at a person's feet, beside a car's middle.
func _target_point(t: Node3D) -> Vector3:
	return t.global_position + (Vector3.UP * 0.3 if t is Vehicle else Vector3.ZERO)


## The predicted flight (gravity and the default air drag, as the physics does), up to the first
## thing it would hit: [points, landing point, landing normal].
func predict(start: Vector3, vel: Vector3) -> Array:
	var pts := PackedVector3Array([start])
	var g := Vector3.DOWN * _gravity()
	var damp := float(ProjectSettings.get_setting("physics/3d/default_linear_damp", 0.1))
	var space := player.get_world_3d().direct_space_state
	var p := start
	var v := vel
	var sub := 2
	var dt := TRAJ_STEP / sub
	for i in TRAJ_MAX:
		var q0 := p
		for k in sub:
			v += g * dt
			v *= maxf(0.0, 1.0 - damp * dt)
			p += v * dt
		var q := PhysicsRayQueryParameters3D.create(q0, p, Throwable.MASK, [player.get_rid()])
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			pts.append(hit.position)
			return [pts, hit.position, hit.normal]
		pts.append(p)
	return [pts, p, Vector3.UP]


func _show_trajectory(power: float) -> void:
	if _traj == null:
		_traj_mesh = ImmediateMesh.new()
		_traj = MeshInstance3D.new()
		_traj.name = "ThrowArc"
		_traj.mesh = _traj_mesh
		_traj.top_level = true
		_traj.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.vertex_color_use_as_albedo = true
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_traj.material_override = m
		_fx_root().add_child(_traj)
		_ring = MeshInstance3D.new()
		_ring.name = "ThrowLanding"
		var pm := PlaneMesh.new()
		pm.size = Vector2(2, 2)
		_ring.mesh = pm
		_ring.top_level = true
		_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var rm := StandardMaterial3D.new()
		rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		rm.albedo_texture = Fx.tex("ring")
		rm.cull_mode = BaseMaterial3D.CULL_DISABLED
		_ring.material_override = rm
		_fx_root().add_child(_ring)
		_traj.global_transform = Transform3D.IDENTITY
		_traj.reset_physics_interpolation()
	var plan := throw_plan(power)
	var r := predict(plan.start, plan.vel)
	var pts: PackedVector3Array = r[0]
	var locked: bool = plan.target != null
	var col := Color(1.0, 0.25, 0.2) if locked else Color(1.0, 0.95, 0.85)
	# a dotted ribbon facing the camera, fading in from the hand
	var cam := player.camera_rig.camera.global_position
	_traj_mesh.clear_surfaces()
	_traj_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := pts.size()
	for i in range(5, n - 1, 2):               # from a little past the hand (close dashes look like blocks)
		var a := pts[i]
		var b := pts[i + 1]
		var side := (b - a).cross(cam - a).normalized() * 0.035
		var c := col
		c.a = 0.85 * clampf(float(i - 4) / 6.0, 0.2, 1.0)
		for v in [a - side, a + side, b + side, a - side, b + side, b - side]:
			_traj_mesh.surface_set_color(c)
			_traj_mesh.surface_add_vertex(v)
	_traj_mesh.surface_end()
	_traj.visible = true
	# the landing ring, as wide as the blast or the fire (a small mark for bottles and stones)
	var rad := float(spec().get("radius", 0.6))
	var nrm: Vector3 = r[2]
	var up := nrm if nrm.length() > 0.5 else Vector3.UP
	var x := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	var z := x.cross(up)
	_ring.global_transform = Transform3D(Basis(x, up, z).scaled(Vector3(rad, 1, rad)), (r[1] as Vector3) + up * 0.06)
	_ring.reset_physics_interpolation()
	(_ring.material_override as StandardMaterial3D).albedo_color = Color(col.r, col.g, col.b, 0.55)
	_ring.visible = true


func _hide_trajectory() -> void:
	if _traj:
		_traj.visible = false
		_ring.visible = false


func _throw(power: float) -> void:
	var id := player.stats.weapon
	var s := spec()
	var from := muzzle_position()
	if not player.stats.take_thrown():
		return
	thrown += 1
	_cooldown = 0.6
	_hide_t = 0.45
	var t := throw_plan(power)
	_hide_trajectory()
	last_thrown = Throwable.launch(_fx_root(), id, t.start, t.vel, player)
	_play("throw")
	player.call("_gun_throw_anim")
	if not aiming:
		aim_hold = 0.4


func _start_reload() -> void:
	reloading = float(spec().reload)
	_play("reload")
	player.call("_gun_reload_anim", reloading)


## Where the crosshair points: the camera ray, from level with the player (so nothing behind
## the player is hit).
func _ray_origin(fwd: Vector3) -> Vector3:
	var cam := player.camera_rig.camera
	var o := cam.global_position
	var chest := player.global_position + Vector3.UP * 1.4
	return o + fwd * maxf(0.0, (chest - o).dot(fwd))


func _update_aim_point() -> void:
	if player.camera_rig == null:
		return
	var cam := player.camera_rig.camera
	var fwd := -cam.global_basis.z
	var o := _ray_origin(fwd)
	var r := _cast(o, o + fwd * float(spec().get("range", 60.0)))
	aim_point = r.position if not r.is_empty() else o + fwd * float(spec().get("range", 60.0))
	var t := hittable(r.collider) if not r.is_empty() else null
	target_alive = t is Pedestrian and not (t as Pedestrian).is_dead()


func _fire(s: Dictionary) -> void:
	player.stats.take_round()
	shots += 1
	_cooldown = float(s.rate)
	Wanted.report("gunfire", player.global_position)
	if not aiming:
		aim_hold = 0.6
	var cam := player.camera_rig.camera
	var fwd := -cam.global_basis.z
	var o := _ray_origin(fwd)
	var chest := player.global_position + Vector3.UP * 1.45
	var muzzle := muzzle_position()
	for i in int(s.pellets):
		var dir := _scatter(fwd, spread_now)
		var end := o + dir * float(s.range)
		var hit := _cast(o, end)
		if not hit.is_empty():
			end = hit.position
		# the gun's own line: a wall between the shooter and the aim point takes the bullet
		var near := _cast(chest, end + (end - chest).normalized() * 0.05)
		if not near.is_empty() and (near.position as Vector3).distance_to(end) > 0.08:
			hit = near
			end = near.position
		_tracer(muzzle, end, i == 0 or _rng.randf() < 0.6)
		if not hit.is_empty():
			var fall := WeaponCatalog.falloff(player.stats.weapon, chest.distance_to(end))
			_impact(hit, (end - chest).normalized(), s, fall)
	_recoil = minf(_recoil + 0.3, 1.2)
	_muzzle_flash()
	if bool(s.get("casings", true)):
		_eject_casing()
	if bool(s.get("smoke", false)):
		_powder_smoke(muzzle, fwd)
	# heavy guns kick the view (a little shake, a FOV punch)
	if player.camera_rig and float(s.recoil) >= 8.0:
		player.camera_rig.shake(clampf(float(s.recoil) / 40.0, 0.0, 0.45))
		player.camera_rig.punch(-clampf(float(s.recoil) * 0.18, 0.0, 3.0))
	_play(player.stats.weapon)
	if player.camera_rig:
		player.camera_rig.rotate_by(Vector2(_rng.randf_range(-0.2, 0.2), -1.0) * deg_to_rad(float(s.recoil)) * 0.12)
	_alert_people(float(s.loud))
	fired.emit(player.stats.weapon)
	if player.stats.clip() == 0 and player.stats.can_reload():
		_start_reload()


func _scatter(fwd: Vector3, deg: float) -> Vector3:
	var a := deg_to_rad(deg) * sqrt(_rng.randf())
	var side := fwd.cross(Vector3.UP).normalized()
	if side.length() < 0.5:
		side = Vector3.RIGHT
	var up := side.cross(fwd).normalized()
	var r := _rng.randf() * TAU
	return (fwd + (side * cos(r) + up * sin(r)) * tan(a)).normalized()


func _cast(a: Vector3, b: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a, b, MASK)
	q.exclude = [player.get_rid()]
	return player.get_world_3d().direct_space_state.intersect_ray(q)


## The thing that takes the hit: the collider or one of its parents (a ragdoll bone belongs to
## the pedestrian a few levels up).
static func hittable(c: Object) -> Node:
	var n := c as Node
	for i in 7:
		if n == null:
			return null
		if n.has_method("take_hit"):
			return n
		n = n.get_parent()
	return null


func _impact(hit: Dictionary, dir: Vector3, s: Dictionary, fall := 1.0) -> void:
	var c: Object = hit.collider
	var pos: Vector3 = hit.position
	var target := hittable(c)
	var dmg: float = float(s.damage) * fall
	var person := target is Pedestrian or c is PhysicalBone3D
	var head := false
	if target is Pedestrian:
		var ped := target as Pedestrian
		if not ped.is_down() and pos.y - ped.global_position.y > 1.5:
			dmg *= HEADSHOT
			head = true
	var push: float = float(s.push) * fall
	if c is RigidBody3D:
		(c as RigidBody3D).apply_impulse(dir * push * 2.0, pos - (c as RigidBody3D).global_position)
	elif c is PhysicalBone3D:
		(c as PhysicalBone3D).apply_impulse(dir * push * 2.5, pos - (c as PhysicalBone3D).global_position)
	last_hit = {"collider": c, "target": target, "position": pos, "damage": dmg}
	if target:
		var was_dead := target is Pedestrian and (target as Pedestrian).is_dead()
		target.call("take_hit", dmg, player, "bullet")
		if target is Pedestrian and not was_dead:
			_on_ped_hit(target as Pedestrian, dir)
			var died := (target as Pedestrian).is_dead()
			var kind := "head" if head else "hit"
			if died:
				kind = "head_kill" if head else "kill"
			marker.emit(kind)
	var n: Vector3 = hit.normal
	if person:
		_puff(pos, n, Color(0.55, 0.02, 0.02), 10, 1.6)
		Blood.gunshot(_fx_root(), pos, dir)
	elif c is Vehicle:
		_puff(pos, n, Color(1.0, 0.8, 0.35), 8, 4.0, true)
		_hole(c as Node3D, pos, n)
	else:
		_puff(pos, n, Color(0.62, 0.57, 0.48), 8, 1.4)
		if not target:
			_hole(c as Node3D, pos, n)


## A bullet that knocks someone down throws them along the shot (on top of the ragdoll the
## hit already started). The dead drop their own cash (Pedestrian).
func _on_ped_hit(ped: Pedestrian, dir: Vector3) -> void:
	if ped.is_down() and ped.ragdoll:
		ped.ragdoll.push(dir * 30.0)


# ------------------------------------------------------------------- effects --

func muzzle_position() -> Vector3:
	if _pivot and player.weapon_holder:
		return _pivot.global_transform * WeaponModel.MUZZLE.get(_gun_id, Vector3.ZERO)
	return player.global_position + Vector3.UP * 1.4 + player.global_basis.z * -0.6


func _update_model() -> void:
	var id: String = player.stats.weapon if is_armed() or _melee_in_hand() else ""
	if id != _gun_id:
		_gun_id = id
		if _gun:
			# the flash and its light live on the gun: keep them when it goes
			_flash.reparent(_pivot, false)
			_light.reparent(_pivot, false)
			_gun.queue_free()
			_gun = null
		if id != "" and _ensure_pivot():
			_gun = WeaponModel.build(id)
			_pivot.add_child(_gun)
			_flash.reparent(_gun, false)
			_flash.position = WeaponModel.MUZZLE.get(id, Vector3.ZERO) + Vector3(0, 0, -0.06)
			_light.reparent(_gun, false)
			_light.position = WeaponModel.MUZZLE.get(id, Vector3.ZERO) + Vector3(0, 0, -0.15)
			if id == "molotov":
				_rag_fire = FirePatch.flame_particles(0.18, 10, 0.02)
				_rag_fire.position = Vector3(0.01, 0.24, 0)
				_gun.add_child(_rag_fire)
			else:
				_rag_fire = null
	if _gun:
		_gun.visible = _gun_visible()
		# the kick: muzzle up, gun back into the hand
		_gun.rotation.x = _recoil * deg_to_rad(float(spec().get("recoil", 0.0))) * 1.6
		_gun.position.z = _recoil * 0.025


func _ensure_pivot() -> bool:
	if _pivot:
		return true
	if player.weapon_holder == null:
		return false
	_pivot = Node3D.new()
	_pivot.name = "GunPivot"
	var z := -HAND_BARREL.normalized()
	var y := HAND_UP.normalized()
	var x := y.cross(z).normalized()
	y = z.cross(x).normalized()
	_pivot.transform = Transform3D(Basis(x, y, z), HAND_GRIP)
	player.weapon_holder.add_child(_pivot)
	_flash = MeshInstance3D.new()
	_flash.name = "Flash"
	_flash.mesh = _flash_mesh()
	_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash.visible = false
	_pivot.add_child(_flash)
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.72, 0.35)
	_light.light_energy = 2.5
	_light.omni_range = 5.0
	_light.visible = false
	_pivot.add_child(_light)
	return true


## Three crossed quads with a hot radial gradient: a star from the front, a cone from the side.
func _flash_mesh() -> ArrayMesh:
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.95, 0.75, 1.0))
	g.set_color(1, Color(1.0, 0.45, 0.05, 0.0))
	g.add_point(0.35, Color(1.0, 0.75, 0.3, 0.85))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 64
	tex.height = 64
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_texture = tex
	m.no_depth_test = false
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var side := QuadMesh.new()
	side.size = Vector2(0.13, 0.3)
	st.append_from(side, 0, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO))
	st.append_from(side, 0, Transform3D(Basis(Vector3.BACK, PI * 0.5) * Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO))
	var front := QuadMesh.new()
	front.size = Vector2(0.2, 0.2)
	st.append_from(front, 0, Transform3D(Basis(), Vector3(0, 0, 0.04)))
	var mesh := st.commit()
	mesh.surface_set_material(0, m)
	return mesh


func _muzzle_flash() -> void:
	_flash_t = 0.05
	if _flash:
		_flash.rotation.z = _rng.randf() * TAU
		var big := {"assault_rifle": 1.3, "lmg": 1.5, "sniper": 1.8, "boca_bedj_pistol": 1.5, "boca_bedj_shotgun": 2.2}
		_flash.scale = Vector3.ONE * _rng.randf_range(0.8, 1.25) * float(big.get(_gun_id, 1.0))


## Homemade guns: a grey-brown cloud of black powder out of the muzzle, hanging a moment.
func _powder_smoke(at: Vector3, fwd: Vector3) -> void:
	var p := Fx.particles("smoke", 14, 1.8, Vector2(0.4, 0.9))
	p.one_shot = true
	p.explosiveness = 0.9
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.05
	p.direction = fwd
	p.spread = 18.0
	p.initial_velocity_min = 1.5
	p.initial_velocity_max = 5.0
	p.damping_min = 4.0
	p.damping_max = 7.0
	p.gravity = Vector3(0.2, 0.5, 0.1)
	var grow := Curve.new()
	grow.max_value = 2.0
	grow.add_point(Vector2(0, 0.3))
	grow.add_point(Vector2(1, 2.0))
	p.scale_amount_curve = grow
	p.color_ramp = Fx.smoke_ramp(0.45, 0.8)
	p.emitting = true
	_fx_root().add_child(p)
	p.global_position = at
	Fx.placed(p)
	get_tree().create_timer(2.0).timeout.connect(p.queue_free)


## A bright streak from the muzzle to the hit: a hot core and a wider soft glow, shooting
## towards the target over a couple of frames and fading, glowing through the dust haze.
func _tracer(from: Vector3, to: Vector3, show: bool) -> void:
	if show:
		tracer(_fx_root(), from, to)


## The tracer for anyone's shot (the player's, the police's).
static func tracer(parent: Node, from: Vector3, to: Vector3) -> void:
	if parent == null or from.distance_to(to) < 1.0:
		return
	var len := from.distance_to(to)
	var root := Node3D.new()
	parent.add_child(root)
	root.global_transform = Transform3D(Basis.looking_at(to - from), from)
	var mats := []
	for layer: Array in [[0.022, Color(1.0, 0.92, 0.6, 1.0)], [0.07, Color(1.0, 0.7, 0.3, 0.35)]]:
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(layer[0], layer[0], 1.0)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.disable_fog = true
		m.albedo_color = layer[1]
		box.material = m
		mi.mesh = box
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
		mats.append(m)
	# a streak about 8 m long (or the whole way, if shorter) running from the gun to the hit
	var streak := minf(8.0, len)
	var travel := clampf(len / 300.0, 0.05, 0.16)
	var set_at := func(k: float) -> void:
		var head := lerpf(streak, len, k)
		for c: MeshInstance3D in root.get_children():
			c.scale = Vector3(1, 1, streak)
			c.position = Vector3(0, 0, -(head - streak * 0.5))
	set_at.call(0.0)
	var tw := root.create_tween()
	tw.tween_method(set_at, 0.0, 1.0, travel)
	tw.parallel()
	for m: StandardMaterial3D in mats:
		tw.parallel().tween_property(m, "albedo_color:a", 0.0, travel + 0.14).set_delay(0.03)
	tw.tween_callback(root.queue_free)


func _puff(pos: Vector3, normal: Vector3, col: Color, n: int, speed: float, sparks := false) -> void:
	var p := CPUParticles3D.new()
	p.layers = 2              # not render layer 1: decals (scorch, holes) skip it
	p.one_shot = true
	p.emitting = true
	p.amount = n
	p.lifetime = 0.35 if sparks else 0.6
	p.explosiveness = 1.0
	p.direction = Vector3.UP
	p.spread = 40.0
	p.initial_velocity_min = speed * 0.5
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -9.8 if sparks else -2.0, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.2
	var q := QuadMesh.new()
	q.size = Vector2(0.03, 0.03) if sparks else Vector2(0.09, 0.09)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	if sparks:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	q.material = m
	p.mesh = q
	var ramp := Gradient.new()
	ramp.set_color(0, col)
	ramp.set_color(1, Color(col, 0.0))
	p.color_ramp = ramp
	_fx_root().add_child(p)
	p.global_position = pos + normal * 0.03
	Fx.placed(p)
	if normal.cross(Vector3.UP).length() > 0.01:
		p.global_basis = Basis(Quaternion(Vector3.UP, normal))
	elif normal.y < 0.0:
		p.global_basis = Basis(Vector3.RIGHT, PI)
	get_tree().create_timer(p.lifetime + 0.2).timeout.connect(p.queue_free)


static var _hole_tex: Texture2D


## A bullet hole: a small decal stuck to what was hit (it moves with a vehicle).
func _hole(on: Node3D, pos: Vector3, normal: Vector3) -> void:
	if on == null:
		return
	if _hole_tex == null:
		_hole_tex = _make_hole_texture()
	var d := Decal.new()
	d.texture_albedo = _hole_tex
	d.size = Vector3(0.09, 0.06, 0.09)
	d.cull_mask = 1
	d.upper_fade = 0.0
	d.lower_fade = 0.0
	on.add_child(d)
	var up := normal
	var ref := Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
	var x := ref.cross(up).normalized()
	var z := x.cross(up).normalized()
	d.global_transform = Transform3D(Basis(x, up, z).rotated(up, _rng.randf() * TAU), pos)
	_holes.append(d)
	while _holes.size() > MAX_HOLES:
		var old: Node = _holes.pop_front()
		if is_instance_valid(old):
			old.queue_free()


static func _make_hole_texture() -> ImageTexture:
	var n := 32
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for y in n:
		for x in n:
			var d := Vector2(x - n * 0.5 + 0.5, y - n * 0.5 + 0.5).length() / (n * 0.5)
			var a := 0.0
			var c := 0.02
			if d < 0.32:
				a = 1.0
			elif d < 0.7:
				a = (1.0 - (d - 0.32) / 0.38) * 0.75 * rng.randf_range(0.6, 1.0)
				c = 0.12
			img.set_pixel(x, y, Color(c, c * 0.95, c * 0.9, a))
	return ImageTexture.create_from_image(img)


## Brass out of the ejection port, to the right and up, bouncing once on the ground.
func _eject_casing() -> void:
	if _gun == null or not _gun.is_visible_in_tree() or not WeaponModel.PORT.has(_gun_id):
		return
	var mi := WeaponModel.build("casing")
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_root().add_child(mi)
	var gb := _gun.global_basis
	mi.global_position = _gun.global_transform * WeaponModel.PORT.get(_gun_id, Vector3.ZERO)
	var v := gb.x * _rng.randf_range(1.6, 2.4) + Vector3.UP * _rng.randf_range(1.2, 2.0) + gb.z * 0.3
	var r := player.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(mi.global_position, mi.global_position + Vector3.DOWN * 4.0, 1))
	var floor_y: float = (r.position as Vector3).y + 0.005 if not r.is_empty() else mi.global_position.y - 1.4
	_casings.append({"node": mi, "v": v, "floor": floor_y, "t": 0.0, "spin": Vector3(_rng.randf() * 20, _rng.randf() * 20, 0)})
	while _casings.size() > MAX_CASINGS:
		var old: Dictionary = _casings.pop_front()
		if is_instance_valid(old.node):
			old.node.queue_free()


func _update_casings(delta: float) -> void:
	for i in range(_casings.size() - 1, -1, -1):
		var c: Dictionary = _casings[i]
		var mi: MeshInstance3D = c.node
		if not is_instance_valid(mi):
			_casings.remove_at(i)
			continue
		c.t += delta
		if c.t > 8.0:
			mi.queue_free()
			_casings.remove_at(i)
			continue
		var v: Vector3 = c.v
		if v == Vector3.ZERO:
			continue
		v.y -= 9.8 * delta
		var p := mi.global_position + v * delta
		mi.rotation += (c.spin as Vector3) * delta
		if p.y <= c.floor:
			p.y = c.floor
			if absf(v.y) > 1.0:
				v = Vector3(v.x * 0.4, -v.y * 0.3, v.z * 0.4)
			else:
				v = Vector3.ZERO
				mi.rotation = Vector3(PI * 0.5, mi.rotation.y, 0)
		c.v = v
		mi.global_position = p


func _fx_root() -> Node:
	return player.get_parent()


func _play(id: String) -> void:
	if _audio == null or not _audio.is_inside_tree():
		return
	_audio.stream = GunSound.get_stream(id)
	_audio.volume_db = 0.0 if WeaponCatalog.is_gun(id) else -8.0
	_audio.play()


func play_pickup(cash: bool) -> void:
	_play("cash" if cash else "pickup")


## Gunfire: everyone near enough to hear it runs (GTA panic); louder guns carry further.
func _alert_people(loud: float) -> void:
	var at := player.global_position
	var r := 45.0 * loud
	for n in get_tree().get_nodes_in_group("pedestrians"):
		var ped := n as Pedestrian
		if ped and ped.global_position.distance_squared_to(at) < r * r:
			ped.hear_gunshot(at)
