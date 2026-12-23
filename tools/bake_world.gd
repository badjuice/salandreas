extends SceneTree
## Builds the Espargos world from data/espargos (output of tools/convert_maps.py) and saves
## it as res://scenes/world/espargos.scn, plus editable materials in res://assets/materials/.
##
## Run from the project folder (after `godot --headless --import` so textures are imported):
##   godot --headless --script res://tools/bake_world.gd

const DATA_DIR := "res://data/espargos"
const OUT_SCENE := "res://scenes/world/espargos.scn"
const MAT_DIR := "res://assets/materials"
const TEX := "res://assets/textures/prototype/"
const GRID := "res://assets/textures/grid/"    # the game's own pack (tools/make_textures.py)
const PHOTO := "res://assets/textures/polyhaven/"   # CC0 photo textures (placeholders)


func _init() -> void:
	var t0 := Time.get_ticks_msec()
	var map := MapData.new()
	if map.load_dir(DATA_DIR) != OK:
		push_error("could not load map data from " + DATA_DIR)
		quit(1)
		return
	print("[bake] map: %d buildings, %d roads, %d trees, %dx%d heightmap" % [
		map.buildings.size(), map.roads.size(), map.trees.size(), map.cols, map.rows])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(MAT_DIR))
	var mats := _materials(map)

	# vehicle parking spots (also marked on the museum's scale model)
	var sp0 := _spawn_point(map)
	var vspawns := VehicleSpawns.compute(map, Vector3(sp0.x, sp0.y, sp0.z))
	map.set_meta("vehicle_spawns", vspawns)
	print("[bake] %d vehicle spawns" % vspawns.size())
	var pspawns := PickupSpawns.compute(map, Vector3(sp0.x, sp0.y, sp0.z))
	pspawns += RangeBuilder.pickup_spots(map)
	print("[bake] %d pickups" % pspawns.size())
	var root := Node3D.new()
	root.name = "Espargos"
	root.add_child(TerrainBuilder.build(map, mats.terrain, mats.get("terrain_base")))
	print("[bake] terrain done (%d ms)" % (Time.get_ticks_msec() - t0))
	root.add_child(RoadBuilder.build(map, mats))
	root.add_child(IslandRoadBuilder.build(map, mats))
	print("[bake] roads done (%d ms)" % (Time.get_ticks_msec() - t0))
	root.add_child(BuildingBuilder.build(map, mats.walls, mats.roof, mats.kind_walls, mats))
	print("[bake] buildings done (%d ms)" % (Time.get_ticks_msec() - t0))
	root.add_child(VegetationBuilder.build(map, mats))
	print("[bake] vegetation done (%d ms)" % (Time.get_ticks_msec() - t0))
	root.add_child(LandmarkBuilder.build(map, mats))
	root.add_child(AntennaBuilder.build(map, mats))
	root.add_child(CommTowerBuilder.build(map, mats))
	root.add_child(WallBuilder.build(map, mats))
	root.add_child(AirportBuilder.build(map, mats))
	print("[bake] landmarks, antennas, walls, airport done (%d ms)" % (Time.get_ticks_msec() - t0))
	var port: Array = PortBuilder.build(map, mats)
	root.add_child(port[0])
	root.add_child(SeaBuilder.build(map, mats.sea, port[1]))
	root.add_child(UnderwaterBuilder.build(map, mats))
	print("[bake] port, sea and underwater done (%d ms)" % (Time.get_ticks_msec() - t0))
	root.add_child(BridgeBuilder.build(map, mats))
	var dev := Node3D.new()
	dev.name = "DevIslands"
	dev.add_child(GymBuilder.build(map, mats))
	dev.add_child(ZooBuilder.build(map, mats))
	dev.add_child(MuseumBuilder.build(map, mats))
	dev.add_child(RangeBuilder.build(map, mats))
	dev.add_child(GymBuilder.town_pads(map, mats))
	dev.add_child(PalmIsletBuilder.build(map, mats))
	# minimap / big map icons for the three islets
	for isl in map.islands:
		if isl.kind == "palm":          # the sandbank is a secret: no blip
			continue
		var mk := Marker3D.new()
		mk.name = "Blip_" + isl.kind
		var c: Vector2 = isl.center
		mk.position = Vector3(c.x, isl.plateau, c.y)
		mk.set_meta("blip", isl.kind)
		mk.set_meta("label", isl.name)
		mk.add_to_group("map_blip", true)
		dev.add_child(mk)
	root.add_child(dev)
	print("[bake] bridges, gym, zoo, museum done (%d ms)" % (Time.get_ticks_msec() - t0))
	root.set_meta("sea_level", map.sea_level)
	root.add_child(LocationInfo.build(map))
	root.add_child(MinimapGeometry.build(map))
	root.add_child(_bounds(map))
	var spawn := Marker3D.new()
	spawn.name = "PlayerSpawn"
	var sp := _spawn_point(map)
	spawn.position = Vector3(sp.x, sp.y, sp.z)
	spawn.rotation.y = sp.w
	root.add_child(spawn)
	var vs := Node3D.new()
	vs.name = "VehicleSpawns"
	for i in vspawns.size():
		var v: Dictionary = vspawns[i]
		var mk := Marker3D.new()
		mk.name = "%s_%d" % [v.id, i]
		mk.position = v.pos
		mk.rotation.y = v.yaw
		mk.set_meta("model", v.id)
		mk.set_meta("color", v.color)
		vs.add_child(mk)
	root.add_child(vs)
	var ps := Node3D.new()
	ps.name = "PickupSpawns"
	for i in pspawns.size():
		var pk: Dictionary = pspawns[i]
		var mk := Marker3D.new()
		mk.name = "%s_%d" % [pk.kind, i]
		mk.position = pk.pos
		mk.set_meta("kind", pk.kind)
		if pk.has("respawn"):
			mk.set_meta("respawn", pk.respawn)
		ps.add_child(mk)
	root.add_child(ps)
	# traffic and pedestrians: the road network, and spots where people stand, chat or sit
	root.add_child(RoadGraph.build(map))
	root.add_child(_ped_spots(map))

	_set_owner(root, root)
	var packed := PackedScene.new()
	var err := packed.pack(root)
	if err == OK:
		err = ResourceSaver.save(packed, OUT_SCENE, ResourceSaver.FLAG_COMPRESS)
	root.free()
	if err != OK:
		push_error("failed to save world scene: %s" % error_string(err))
		quit(1)
		return
	print("[bake] saved %s in %d ms" % [OUT_SCENE, Time.get_ticks_msec() - t0])
	quit(0)


func _materials(map: MapData) -> Dictionary:
	var m := {}
	# terrain
	var sh := ShaderMaterial.new()
	sh.shader = load("res://shaders/terrain.gdshader")
	sh.set_shader_parameter("noise_large", _noise(512, 0.012, 3, 11))
	sh.set_shader_parameter("noise_detail", _noise(512, 0.03, 4, 23))
	sh.set_shader_parameter("green_mask", load(map.green_mask_path))
	# mask pixels sit on heightmap samples: shift by half a pixel
	sh.set_shader_parameter("map_origin", map.origin - Vector2.ONE * map.step * 0.5)
	sh.set_shader_parameter("map_size", Vector2(map.cols, map.rows) * map.step)
	if map.coast_mask_path != "":
		sh.set_shader_parameter("coast_mask", load(map.coast_mask_path))
	sh.set_shader_parameter("sea_level", map.sea_level)
	if FileAccess.file_exists(DATA_DIR.path_join("rock_mask.png")):
		sh.set_shader_parameter("rock_mask", load(DATA_DIR.path_join("rock_mask.png")))
	# OpenStreetMap land cover (tools/osm_ground.py)
	if map.landcover_a_path != "":
		sh.set_shader_parameter("landcover_a", load(map.landcover_a_path))
	if map.landcover_b_path != "":
		sh.set_shader_parameter("landcover_b", load(map.landcover_b_path))
	sh.set_shader_parameter("bare_rock_tex", load(PHOTO + "dry_ground_rocks_diff.jpg"))
	m.terrain = _save(sh, "terrain")
	# the rest of the island (8 m base): the same ground, its own beach mask, no town masks
	if map.base != null:
		var bsh: ShaderMaterial = sh.duplicate()
		var blank := ImageTexture.create_from_image(Image.create_empty(4, 4, false, Image.FORMAT_L8))
		var g := map.base
		bsh.set_shader_parameter("map_origin", g.origin - Vector2.ONE * g.step * 0.5)
		bsh.set_shader_parameter("map_size", Vector2(g.cols, g.rows) * g.step)
		bsh.set_shader_parameter("coast_mask", load(map.base_coast_mask_path))
		bsh.set_shader_parameter("green_mask", blank)
		bsh.set_shader_parameter("rock_mask", blank)
		var blank4 := ImageTexture.create_from_image(Image.create_empty(4, 4, false, Image.FORMAT_RGBA8))
		bsh.set_shader_parameter("landcover_a", blank4)
		bsh.set_shader_parameter("landcover_b", blank4)
		m.terrain_base = _save(bsh, "terrain_base")
	# sea
	var sea := ShaderMaterial.new()
	sea.shader = load("res://shaders/sea.gdshader")
	sea.set_shader_parameter("heightmap", SeaBuilder.height_texture(map))
	sea.set_shader_parameter("map_origin", map.origin)
	sea.set_shader_parameter("map_size", Vector2(map.cols - 1, map.rows - 1) * map.step)
	sea.set_shader_parameter("map_texels", Vector2(map.cols, map.rows))
	sea.set_shader_parameter("sea_level", map.sea_level)
	sea.set_shader_parameter("island_center", map.origin + map.size * 0.5)
	# the swell fades out just inside the fine water grid's edge (a rectangle round the core)
	sea.set_shader_parameter("wave_half", map.size * 0.5)
	sea.set_shader_parameter("wave_fade_start", -150.0)
	sea.set_shader_parameter("wave_fade_end", SeaBuilder.GRID_MARGIN * 0.8)
	if map.base != null:
		var g := map.base
		sea.set_shader_parameter("has_base", true)
		sea.set_shader_parameter("base_heightmap", SeaBuilder.height_texture(map, g))
		sea.set_shader_parameter("base_origin", g.origin)
		sea.set_shader_parameter("base_size", Vector2(g.cols - 1, g.rows - 1) * g.step)
		sea.set_shader_parameter("base_texels", Vector2(g.cols, g.rows))
	var ripples := _noise(256, 0.06, 3, 41)
	ripples.as_normal_map = true
	ripples.bump_strength = 6.0
	sea.set_shader_parameter("ripple_noise", ripples)
	m.sea = _save(sea, "sea")
	# roads (world-space triplanar so overlapping pieces match)
	# roads, sidewalks and roofs get world-XZ UVs from the builders (MeshBuilder.planar_uv)
	m.road = _save(_planar(_tex_mat(GRID + "asphalt.png", Color(1, 1, 1), 1.0, false), 0.25), "road")
	# the airport: dark rubbered runway, taxiways like the roads, pale concrete apron; paint;
	# edge lights (glowing caps); the windsock's orange
	# (Poly Haven CC0 photo textures, assets/textures/polyhaven: placeholders with real detail)
	m.runway = _save(_planar(_photo_mat("asphalt_02", Color(0.9, 0.9, 0.92)), 0.22), "runway")
	m.taxiway = _save(_planar(_photo_mat("asphalt_04", Color(0.95, 0.95, 0.95)), 0.25), "taxiway")
	# one texture tile = 4 x 4 slabs of 5 m, each turned and shaded a little differently
	m.apron = _save(_planar(_photo_mat("apron_slab", Color(1, 1, 1)), 0.05), "apron")
	m.paint_white = _save(_color_mat(Color(0.9, 0.9, 0.88)), "paint_white")
	m.paint_yellow = _save(_color_mat(Color(0.95, 0.72, 0.1)), "paint_yellow")
	m.sock_orange = _save(_color_mat(Color(0.95, 0.35, 0.05)), "sock_orange")
	for lc in [["white", Color(1.0, 0.95, 0.85)], ["green", Color(0.2, 1.0, 0.35)], ["blue", Color(0.25, 0.45, 1.0)]]:
		var lm := _color_mat(lc[1])
		lm.emission_enabled = true
		lm.emission = lc[1]
		lm.emission_energy_multiplier = 2.5
		m["light_" + lc[0]] = _save(lm, "airport_light_" + lc[0])
	# sidewalks: calçada portuguesa on the main streets, basalt cobbles on the others
	m.sidewalk = _save(_planar(_tex_mat(GRID + "calcada.png", Color(1, 1, 1), 1.0, false), 0.5), "sidewalk")
	m.sidewalk_variants = []
	for pat in ["diagonal", "xadrez", "flores", "malha"]:
		m.sidewalk_variants.append(_save(_planar(_tex_mat(GRID + "calcada_%s.png" % pat, Color(1, 1, 1), 1.0, false), 0.5), "sidewalk_" + pat))
	m.sidewalk_cobble = _save(_planar(_tex_mat(GRID + "cobble.png", Color(1, 1, 1), 1.0, false), 0.5), "sidewalk_cobble")
	m.curb = _save(_tex_mat(TEX + "Light/texture_13.png", Color(0.75, 0.75, 0.75), 1.0, true), "curb")
	m.roof = _save(_planar(_tex_mat(GRID + "roof_grid.png", Color(1, 1, 1), 1.0, false), 0.25), "roof")
	# building walls: grid pack, one material per palette plus its plinth band (BuildingBuilder
	# picks the palette by height and neighbourhood)
	m.walls = []
	m.wall_by = {}
	m.band_by = {}
	for pal in BuildingBuilder.PALETTES:
		var w := _save(_tex_mat(GRID + "wall_%s.png" % pal, Color.WHITE, 1.0, false), "wall_" + pal)
		m.wall_by[pal] = w
		m.walls.append(w)
		m.band_by[pal] = _save(_tex_mat(GRID + "band_%s.png" % pal, Color.WHITE, 1.0, false), "band_" + pal)
	# landmark buildings: palette per kind (police, hospital...)
	m.kind_walls = {}
	for spec in [["police", "sky"], ["hospital", "cream"], ["fire_station", "terracotta"], ["church", "cream"],
			["school", "ochre"]]:
		m.kind_walls[spec[0]] = m.wall_by[spec[1]]
	for spec in [["tower", "Light/texture_01.png", Color(0.95, 0.95, 0.95)],
			["tank", "Light/texture_01.png", Color(0.85, 0.87, 0.88)]]:
		m.kind_walls[spec[0]] = _save(_tex_mat(TEX + spec[1], spec[2], 1.0, false), "wall_" + spec[0])
	# landmark details (LandmarkBuilder)
	for spec in [["police_blue", Color(0.08, 0.2, 0.55)], ["hospital_red", Color(0.8, 0.06, 0.06)],
			["white", Color(0.95, 0.95, 0.93)], ["garage", Color(0.62, 0.08, 0.05)],
			["garage_rib", Color(0.45, 0.05, 0.03)], ["fire_wall", Color(0.72, 0.12, 0.08)],
			["church_wall", Color(0.96, 0.93, 0.85)], ["bell_dark", Color(0.12, 0.1, 0.09)],
			["roof_tile", Color(0.62, 0.28, 0.18)], ["metal", Color(0.55, 0.56, 0.58)],
			["mast_red", Color(0.8, 0.12, 0.1)], ["turf", Color(0.27, 0.52, 0.22)],
			["dirt_pitch", Color(0.70, 0.50, 0.36)], ["court", Color(0.22, 0.42, 0.52)],
			["net", Color(0.2, 0.2, 0.2)], ["stadium_wall", Color(0.93, 0.89, 0.80)],
			["pool_deck", Color(0.9, 0.9, 0.87)], ["stone", Color(0.80, 0.76, 0.68)],
			["statue", Color(0.93, 0.93, 0.9)], ["flag_blue", Color(0.0, 0.25, 0.6)],
			["flag_white", Color(1, 1, 1)], ["flag_red", Color(0.8, 0.1, 0.1)]]:
		m[spec[0]] = _save(_color_mat(spec[1]), "lm_" + spec[0])
	var line := _color_mat(Color(0.97, 0.97, 0.97))
	line.roughness = 0.7
	m.line = _save(line, "lm_line")
	var glass := _color_mat(Color(0.12, 0.16, 0.2))
	glass.roughness = 0.15
	glass.metallic = 0.3
	m.glass = _save(glass, "lm_glass")
	# miniature water (museum town model and boat tank): rippled, see-through
	var water := ShaderMaterial.new()
	water.shader = load("res://shaders/model_water.gdshader")
	m.water = _save(water, "lm_water")
	for spec in [["lamp", Color(1.0, 0.97, 0.85), 2.0], ["beacon", Color(1.0, 0.1, 0.05), 4.0]]:
		var e := _color_mat(spec[1])
		e.emission_enabled = true
		e.emission = spec[1]
		e.emission_energy_multiplier = spec[2]
		m[spec[0]] = _save(e, "lm_" + spec[0])
	m.plaza = _save(_planar(_tex_mat(GRID + "calcada.png", Color(1.0, 0.97, 0.92), 1.0, false), 0.5), "plaza")
	m.tartan = _save(_planar(_tex_mat(TEX + "Light/texture_01.png", Color(0.70, 0.27, 0.20), 1.0, false), 0.1), "tartan")
	m.track = _save(_planar(_tex_mat(TEX + "Light/texture_01.png", Color(0.78, 0.66, 0.52), 1.0, false), 0.1), "track")
	# port (PortBuilder)
	m.quay = _save(_planar(_tex_mat(TEX + "Light/texture_07.png", Color(0.86, 0.86, 0.84), 1.0, false), 0.3), "quay")
	m.quay_wall = _save(_tex_mat(TEX + "Light/texture_13.png", Color(0.62, 0.60, 0.56), 1.0, false), "quay_wall")
	for spec in [["quay_edge", Color(0.95, 0.80, 0.15)], ["bollard", Color(0.12, 0.12, 0.13)],
			["deck", Color(0.55, 0.40, 0.26)], ["pile", Color(0.36, 0.26, 0.18)],
			["boulder", Color(0.45, 0.42, 0.40)], ["shed_wall", Color(0.88, 0.86, 0.80)],
			["shed_roof", Color(0.42, 0.46, 0.50)], ["shed_door", Color(0.20, 0.40, 0.60)],
			["crate", Color(0.62, 0.45, 0.25)], ["barrel", Color(0.15, 0.35, 0.65)],
			["boat_inside", Color(0.93, 0.92, 0.88)], ["motor", Color(0.15, 0.15, 0.17)]]:
		m[spec[0]] = _save(_color_mat(spec[1]), "port_" + spec[0])
	m.crate = _save(_tex_mat(GRID + "crate.png", Color.WHITE, 1.0, true), "port_crate")
	# vegetation
	m.palm_trunk = _save(_color_mat(Color(0.52, 0.42, 0.30)), "palm_trunk")
	var frond := _color_mat(Color(0.30, 0.50, 0.18))
	frond.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.palm_frond = _save(frond, "palm_frond")
	m.trunk = _save(_color_mat(Color(0.36, 0.26, 0.18)), "tree_trunk")
	m.crown = _save(_color_mat(Color(0.33, 0.45, 0.20)), "tree_crown")
	m.shrub = _save(_color_mat(Color(0.47, 0.50, 0.27)), "shrub")
	m.grass = _save(_color_mat(Color(0.74, 0.66, 0.40)), "dry_grass")
	m.rock = _save(_color_mat(Color(0.50, 0.44, 0.38)), "rock")
	# vegetation variety
	for spec in [["crown_alt", Color(0.40, 0.50, 0.22)], ["crown_dry", Color(0.47, 0.47, 0.25)],
			["tamarisk", Color(0.42, 0.50, 0.40)], ["shrub_alt", Color(0.40, 0.44, 0.22)],
			["calotropis", Color(0.60, 0.68, 0.55)], ["calotropis_stem", Color(0.75, 0.73, 0.62)],
			["succulent", Color(0.45, 0.58, 0.22)], ["succulent_red", Color(0.62, 0.38, 0.22)],
			["euphorbia", Color(0.32, 0.46, 0.28)], ["deadwood", Color(0.55, 0.50, 0.44)],
			["grass_green", Color(0.58, 0.60, 0.33)], ["rock_dark", Color(0.27, 0.25, 0.24)]]:
		m[spec[0]] = _save(_color_mat(spec[1]), "veg_" + spec[0])
	# tree pits on the sidewalks: soil, little bushes, flowers (bougainvillea, periwinkle...)
	for spec in [["pit_dirt", Color(0.30, 0.21, 0.14)], ["pit_green", Color(0.20, 0.42, 0.14)],
			["pit_green_alt", Color(0.28, 0.50, 0.18)], ["flower_red", Color(0.85, 0.12, 0.15)],
			["flower_pink", Color(0.92, 0.35, 0.62)], ["flower_white", Color(0.96, 0.95, 0.92)],
			["flower_yellow", Color(0.98, 0.80, 0.15)], ["flower_purple", Color(0.58, 0.30, 0.75)]]:
		m[spec[0]] = _save(_color_mat(spec[1]), "veg_" + spec[0])
	# underwater
	m.kelp = _save(_sway_mat(Color(0.36, 0.33, 0.12), Color(0.25, 0.38, 0.15), 0.03, 4.0), "uw_kelp")
	m.kelp_alt = _save(_sway_mat(Color(0.22, 0.42, 0.2), Color(0.35, 0.45, 0.18), 0.025, 4.0), "uw_kelp_alt")
	m.seagrass = _save(_sway_mat(Color(0.30, 0.50, 0.22), Color(0.45, 0.55, 0.25), 0.9, 0.5), "uw_seagrass")
	m.seagrass_static = _save(_color_mat(Color(0.3, 0.45, 0.2)), "uw_weed")
	m.sea_rock = _save(_color_mat(Color(0.36, 0.36, 0.33)), "uw_rock")
	m.coral = _save(_color_mat(Color(0.85, 0.45, 0.40)), "uw_coral")
	m.starfish = _save(_color_mat(Color(0.9, 0.45, 0.15)), "uw_starfish")
	m.sand = _save(_color_mat(Color(0.86, 0.80, 0.64)), "uw_sand")
	var fish := ShaderMaterial.new()
	fish.shader = load("res://shaders/fish.gdshader")
	m.fish = _save(fish, "uw_fish")
	# town details, antennas, bridges
	for spec in [["tank", Color(0.10, 0.10, 0.11)], ["rebar", Color(0.42, 0.25, 0.15)], ["roof_slab", Color(0.70, 0.68, 0.64)],
			["door_metal", Color(0.30, 0.38, 0.42)], ["stone_cap", Color(0.62, 0.60, 0.56)], ["dish", Color(0.92, 0.92, 0.90)],
			["cable", Color(0.18, 0.18, 0.2)], ["bridge_steel", Color(0.78, 0.28, 0.16)]]:
		m[spec[0]] = _save(_color_mat(spec[1]), "town_" + spec[0])
	m.wall_block = _save(_tex_mat(TEX + "Light/texture_13.png", Color(0.86, 0.84, 0.80), 1.0, false), "town_wall_block")
	m.stone_wall = _save(_tex_mat(TEX + "Dark/texture_13.png", Color(0.85, 0.78, 0.70), 1.0, false), "town_stone_wall")
	# development islands
	for spec in [["dev_green", Color(0.35, 0.72, 0.35)], ["dev_orange", Color(0.95, 0.58, 0.15)],
			["dev_red", Color(0.82, 0.18, 0.15)], ["dev_blue", Color(0.2, 0.45, 0.85)], ["dev_grey", Color(0.55, 0.56, 0.58)],
			["dev_panel", Color(0.13, 0.14, 0.16)], ["dev_plinth", Color(0.85, 0.84, 0.80)], ["dev_figure", Color(0.25, 0.55, 0.85)],
			["dev_pad", Color(0.15, 0.3, 0.4)], ["model_ground", Color(0.80, 0.68, 0.50)],
			["model_road", Color(0.25, 0.25, 0.27)], ["dev_yellow", Color(0.95, 0.82, 0.15)],
			["dev_purple", Color(0.55, 0.3, 0.75)], ["dev_white", Color(0.95, 0.95, 0.95)]]:
		m[spec[0]] = _save(_color_mat(spec[1]), spec[0])
	# blockout floor (2 m tiles with 1 m lines, so the gym stays measurable)
	var grid := _tex_mat(GRID + "floor_orange.png", Color.WHITE, 0.5, true)
	m.dev_grid = _save(grid, "dev_grid")
	var ghost := _color_mat(Color(0.3, 0.7, 1.0, 0.35))
	ghost.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.dev_ghost = _save(ghost, "dev_ghost")
	var aq := _color_mat(Color(0.55, 0.8, 0.95, 0.25))
	aq.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	aq.roughness = 0.05
	aq.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.aquarium_glass = _save(aq, "dev_aquarium_glass")
	return m


func _sway_mat(a: Color, b: Color, strength: float, tip: float) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/sway.gdshader")
	mat.set_shader_parameter("albedo", a)
	mat.set_shader_parameter("albedo_alt", b)
	mat.set_shader_parameter("strength", strength)
	mat.set_shader_parameter("tip_height", tip)
	mat.set_shader_parameter("speed", 0.8)
	return mat


func _tex_mat(path: String, tint: Color, scale: float, world_triplanar: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load(path)
	mat.albedo_color = tint
	mat.roughness = 0.9
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if world_triplanar:
		mat.uv1_triplanar = true
		mat.uv1_world_triplanar = true
		mat.uv1_triplanar_sharpness = 4.0
		mat.uv1_scale = Vector3(scale, scale, scale)
	return mat


## A Poly Haven photo texture (diffuse + OpenGL normal map) from assets/textures/polyhaven.
func _photo_mat(id: String, tint: Color) -> StandardMaterial3D:
	var mat := _tex_mat(PHOTO + id + "_diff.jpg", tint, 1.0, false)
	mat.normal_enabled = true
	mat.normal_texture = load(PHOTO + id + "_nor.jpg")
	mat.normal_scale = 0.8
	return mat


func _planar(mat: StandardMaterial3D, scale: float) -> StandardMaterial3D:
	mat.uv1_scale = Vector3(scale, scale, 1.0)
	return mat


func _color_mat(c: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = c
	mat.roughness = 0.95
	return mat


func _noise(size: int, freq: float, octaves: int, seed: int) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.seed = seed
	n.frequency = freq
	n.fractal_octaves = octaves
	var tex := NoiseTexture2D.new()
	tex.width = size
	tex.height = size
	tex.seamless = true
	tex.generate_mipmaps = true
	tex.noise = n
	return tex


func _save(mat: Material, name: String) -> Material:
	var path := MAT_DIR.path_join(name + ".tres")
	# big generated images (the sea's height texture) go to their own compressed binary file:
	# written into the .tres as text they made it over 100 MB, more than GitHub takes
	if mat is ShaderMaterial:
		for u in (mat as ShaderMaterial).shader.get_shader_uniform_list():
			var t: Variant = (mat as ShaderMaterial).get_shader_parameter(u.name)
			if t is ImageTexture and (t as ImageTexture).resource_path == "":
				var tp := MAT_DIR.path_join("%s_%s.res" % [name, u.name])
				if ResourceSaver.save(t, tp, ResourceSaver.FLAG_COMPRESS) == OK:
					(t as ImageTexture).take_over_path(tp)
				else:
					push_error("could not save " + tp)
	var err := ResourceSaver.save(mat, path)
	if err != OK:
		push_error("could not save " + path)
		return mat
	mat.take_over_path(path)
	return mat


func _bounds(map: MapData) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "MapBounds"
	body.collision_layer = 1
	body.collision_mask = 0
	var c := map.origin + map.size * 0.5
	var hs := map.size * 0.5
	for spec in [[Vector3(c.x, 0, map.origin.y - 1), Vector3(map.size.x + 4, 400, 2)],
			[Vector3(c.x, 0, map.origin.y + map.size.y + 1), Vector3(map.size.x + 4, 400, 2)],
			[Vector3(map.origin.x - 1, 0, c.y), Vector3(2, 400, map.size.y + 4)],
			[Vector3(map.origin.x + map.size.x + 1, 0, c.y), Vector3(2, 400, map.size.y + 4)]]:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = spec[1]
		cs.shape = box
		cs.position = spec[0]
		body.add_child(cs)
	return body


## Spawn on a major road, as close as possible to the middle of town, facing along the road.
## Returns (x, y, z, yaw).
## People who stay put (GTA: a crowd in the stands, fishermen on the quay): Marker3Ds with
## meta "pose" (sit / stand / talk), facing their -Z.
func _ped_spots(map: MapData) -> Node3D:
	var root := Node3D.new()
	root.name = "PedSpots"
	var rng := RandomNumberGenerator.new()
	rng.seed = 7171
	var i := 0
	for sp: Array in StadiumBuilder.seat_spots(map, 42, rng):
		var mk := Marker3D.new()
		mk.name = "stand_seat_%d" % i
		mk.position = sp[0]
		mk.rotation.y = atan2(-(sp[1] as Vector3).x, -(sp[1] as Vector3).z)
		mk.set_meta("pose", "sit")
		root.add_child(mk)
		i += 1
	if not map.port.is_empty():
		var H: float = map.port.height
		var T: Vector2 = map.port.tangent
		var N: Vector2 = map.port.normal
		var Q: Vector2 = map.port.quay_mid
		# two chatting by the yard, two looking out to sea at the quay edge, one by the lamp
		for e: Array in [[-14.0, -6.0, "talk", T], [-13.0, -6.0, "talk", -T], [4.0, -1.6, "stand", N], [21.0, -1.8, "stand", N],
				[8.0, -12.0, "stand", -N]]:
			var p: Vector2 = Q + T * float(e[0]) + N * float(e[1])
			var f: Vector2 = e[3]
			var mk := Marker3D.new()
			mk.name = "port_%d" % i
			mk.position = Vector3(p.x, H + 0.05, p.y)
			mk.rotation.y = atan2(-f.x, -f.y)
			mk.set_meta("pose", e[2])
			root.add_child(mk)
			i += 1
	print("[bake] %d pedestrian spots" % i)
	return root


const SPAWN_ROOM := 12.0     # no building this close to the spawn: room to look round and move


## No building footprint within `r` of `q`.
func _open_around(map: MapData, q: Vector2, r: float) -> bool:
	for b in map.buildings:
		if (b.center as Vector2).distance_to(q) > r + 60.0:
			continue
		var fp: PackedVector2Array = b.footprint
		if Geometry2D.is_point_in_polygon(q, fp):
			return false
		for i in fp.size():
			var c := Geometry2D.get_closest_point_to_segment(q, fp[i], fp[(i + 1) % fp.size()])
			if c.distance_to(q) < r:
				return false
	return true


func _spawn_point(map: MapData) -> Vector4:
	var town := Vector2.ZERO
	for b in map.buildings:
		town += b.center
	town /= maxi(1, map.buildings.size())
	var best := map.origin + map.size * 0.5
	var best_dir := Vector2(0, -1)
	var best_d := INF
	for road in map.roads:
		var pts: PackedVector3Array = road.points
		for i in pts.size() - 1:
			var a := Vector2(pts[i].x, pts[i].z)
			var b := Vector2(pts[i + 1].x, pts[i + 1].z)
			var q := (a + b) * 0.5
			var d := q.distance_to(town) + (0.0 if road["class"] == "major" else 10000.0) \
				+ (0.0 if road.get("sidewalk", false) else 5000.0)
			# the middle of a street with sidewalks, away from junctions (GTA starts you on a street)
			if d < best_d and a.distance_to(b) > 4.0 and map.road_clearance(q, false, int(road.id)) > 8.0 \
					and _open_around(map, q, SPAWN_ROOM):
				best_d = d
				best = q
				best_dir = (b - a).normalized()
	# face whichever way along the road points more towards the town centre
	if best_dir.dot(town - best) < 0.0:
		best_dir = -best_dir
	var yaw := atan2(-best_dir.x, -best_dir.y)
	return Vector4(best.x, map.height_at(best.x, best.y) + 0.3, best.y, yaw)


func _set_owner(node: Node, owner: Node) -> void:
	for child in node.get_children():
		child.owner = owner
		# instanced scenes (zoo characters) are saved as references, not copied node by node
		if child.scene_file_path == "":
			_set_owner(child, owner)
