class_name VehicleCatalog
extends RefCounted
## The vehicles of Salandreas: fictional names for the ones you see on Sal (GTA does the same
## with real cars). Dimensions in metres, forward is -Z, the driver sits on the left (Cape
## Verde drives on the right).
##
##   nakato_dynamo   Toyota Dyna-like cab-over flatbed truck: slow, heavy, bogs down off-road
##   nakato_aluguer  Toyota HiAce-like minibus, Sal's shared taxi ("aluguer"), sliding door
##   nakato_hilo     Toyota Hilux-like double-cab pickup: good off-road
##   duna_cruiser    Land Cruiser 70-like wagon with snorkel and roof rack: best car off-road
##   brutus_monstro  monster quad: no doors, agile, at home on sand and rock
##   ventania_450    KTM 450 EXC-like enduro bike: fastest off-road
##   ferrarghini     Jongola Ferrarghini, mid-engined supercar after the Italian ones (Ferrari + Lamborghini):
##                   300 km/h, scissor doors, hopeless off the tarmac
##
## Physics (see Vehicle): mass kg, engine N (at the wheels, total), top m/s, grip = road tyre
## friction, offroad_grip = multiplier off the paved roads, offroad_drag = extra slowing on
## sand and rock (1/s), off_top = top speed off the road (km/h: ruts, stones and soft sand),
## off_kw = power at the wheels off the road (kW: what limits a climb), crawl = low-range pull
## off the road at walking pace (x engine), awd_off = the front axle drives too off the road (part-time 4x4), awd = all four driven always, steer = max wheel angle (deg),
## handling / off_handling = how quickly it answers the wheel and catches a slide, on the
## road and off it (1 = an ordinary car), drag = air drag (x a boxy car's: a supercar slips
## through the air), cam = chase-camera distance and height,
## health = how much it takes before it burns and blows up (VehicleDamage; GTA cars: 1000).

const IDS := ["nakato_dynamo", "nakato_aluguer", "nakato_hilo", "duna_cruiser", "brutus_monstro", "ventania_450", "ferrarghini"]

const SPECS := {
	"nakato_dynamo": {
		"name": "Dynamo", "make": "Nakato", "badge": "NAKATO DYNAMO", "kind": "truck",
		"health": 1500.0, "mass": 3400.0, "engine": 19500.0, "top": 38.0, "brake": 30000.0, "grip": 1.3,
		"offroad_grip": 1.05, "offroad_drag": 0.01, "off_top": 100.0, "off_kw": 210.0, "crawl": 2.0, "awd_off": true, "handling": 1.0, "off_handling": 0.95, "drag": 1.3,
		"steer": 34.0,
		"radius": 0.42, "tyre_w": 0.26, "track": 1.62, "axles": [1.75, -1.7], "dual_rear": true,
		"travel": 0.17, "com_y": 0.75, "cam": [9.0, 2.6],
		"colors": [Color(0.72, 0.07, 0.06)],     # always red
	},
	"nakato_aluguer": {
		"name": "Aluguer", "make": "Nakato", "badge": "NAKATO ALUGUER", "kind": "van",
		"health": 1100.0, "mass": 2100.0, "engine": 14500.0, "top": 47.0, "brake": 23000.0, "grip": 1.32,
		"offroad_grip": 1.05, "offroad_drag": 0.015, "off_top": 120.0, "off_kw": 190.0, "crawl": 1.9, "awd_off": true, "handling": 1.1, "off_handling": 1.0, "drag": 1.2,
		"steer": 36.0,
		"radius": 0.36, "tyre_w": 0.22, "track": 1.62, "axles": [1.45, -1.55], "dual_rear": false,
		"travel": 0.16, "com_y": 0.72, "cam": [7.6, 2.2],
		"colors": [Color(0.95, 0.95, 0.94), Color(0.95, 0.95, 0.94), Color(0.78, 0.79, 0.80), Color(0.86, 0.76, 0.42)],
	},
	"nakato_hilo": {
		"name": "Hilo", "make": "Nakato", "badge": "NAKATO HILO", "kind": "pickup",
		"health": 1000.0, "mass": 1850.0, "engine": 15500.0, "top": 57.0, "brake": 22000.0, "grip": 1.42,
		"offroad_grip": 1.2, "offroad_drag": 0.0, "off_top": 170.0, "off_kw": 230.0, "crawl": 1.9, "handling": 1.25, "off_handling": 1.3, "drag": 1.0,
		"steer": 36.0,
		"radius": 0.39, "tyre_w": 0.25, "track": 1.56, "axles": [1.5, -1.5], "dual_rear": false,
		"travel": 0.2, "com_y": 0.65, "cam": [6.6, 2.0],
		"colors": [Color(0.94, 0.94, 0.93), Color(0.72, 0.73, 0.75), Color(0.62, 0.08, 0.08), Color(0.10, 0.11, 0.12), Color(0.18, 0.33, 0.55)],
	},
	"duna_cruiser": {
		"name": "Duna Cruiser", "make": "Nakato", "badge": "DUNA CRUISER", "kind": "wagon",
		"health": 1250.0, "mass": 2250.0, "engine": 17500.0, "top": 55.0, "brake": 24000.0, "grip": 1.4,
		"offroad_grip": 1.28, "offroad_drag": 0.0, "off_top": 170.0, "off_kw": 260.0, "crawl": 2.1, "handling": 1.2, "off_handling": 1.4, "drag": 1.15,
		"steer": 35.0,
		"radius": 0.41, "tyre_w": 0.27, "track": 1.58, "axles": [1.4, -1.45], "dual_rear": false,
		"travel": 0.22, "com_y": 0.72, "cam": [7.0, 2.1],
		"colors": [Color(0.94, 0.93, 0.90), Color(0.80, 0.72, 0.56), Color(0.30, 0.36, 0.26), Color(0.70, 0.71, 0.72)],
	},
	"brutus_monstro": {
		"name": "Monstro", "make": "Brutus", "badge": "BRUTUS MONSTRO", "kind": "quad",
		"health": 650.0, "mass": 380.0, "engine": 4800.0, "top": 43.0, "brake": 5200.0, "grip": 1.45,
		"offroad_grip": 1.3, "offroad_drag": 0.0, "off_top": 145.0, "off_kw": 55.0, "crawl": 1.6, "handling": 1.35, "off_handling": 1.5, "drag": 1.2,
		"steer": 32.0,
		"radius": 0.42, "tyre_w": 0.34, "track": 1.3, "axles": [0.68, -0.66], "dual_rear": false,
		"travel": 0.2, "com_y": 0.42, "cam": [4.6, 1.6],
		"colors": [Color(0.78, 0.10, 0.08), Color(0.95, 0.78, 0.10), Color(0.12, 0.12, 0.13), Color(0.20, 0.55, 0.20)],
	},
	"ventania_450": {
		"name": "450 EXC", "make": "Ventania", "badge": "VENTANIA 450 EXC", "kind": "bike",
		"health": 500.0, "mass": 230.0, "engine": 3600.0, "top": 56.0, "brake": 3400.0, "grip": 1.5,
		"offroad_grip": 1.25, "offroad_drag": 0.0, "off_top": 185.0, "off_kw": 52.0, "crawl": 1.5, "handling": 1.45, "off_handling": 1.5, "drag": 0.9,
		"steer": 26.0,
		"radius": 0.36, "tyre_w": 0.11, "track": 0.5, "axles": [0.74, -0.72], "dual_rear": false,
		"travel": 0.2, "com_y": 0.55, "cam": [4.2, 1.6],
		"colors": [Color(0.97, 0.42, 0.02), Color(0.97, 0.42, 0.02), Color(0.95, 0.95, 0.95)],
	},
	"ferrarghini": {
		"name": "Ferrarghini", "make": "Jongola", "badge": "JONGOLA FERRARGHINI", "kind": "super",
		"health": 900.0, "mass": 1450.0, "engine": 17000.0, "top": 96.0, "brake": 33000.0, "grip": 1.8,
		"offroad_grip": 0.8, "offroad_drag": 0.04, "off_top": 120.0, "off_kw": 150.0, "crawl": 1.2, "awd": true,
		"handling": 1.7, "off_handling": 0.9, "drag": 0.5,
		"steer": 33.0,
		"radius": 0.33, "tyre_w": 0.28, "track": 1.5, "axles": [1.22, -1.22], "dual_rear": false,
		"travel": 0.09, "com_y": 0.38, "cam": [6.0, 1.6], "scissor": true,
		"colors": [Color(0.78, 0.04, 0.03), Color(0.78, 0.04, 0.03), Color(0.98, 0.78, 0.05), Color(0.35, 0.75, 0.12),
			Color(0.96, 0.45, 0.04), Color(0.06, 0.06, 0.07), Color(0.95, 0.95, 0.95)],
	},
}


## Cars are built this much bigger than the measurements above (the player's head and feet
## fit inside); the quad and the bike as they are.
const CAR_SCALE := 1.12
const SCALED_KEYS := ["radius", "tyre_w", "track", "travel", "com_y"]

static var _scaled := {}


## The spec as the game uses it: sizes scaled by size_scale(id) (see raw_spec for the
## numbers the models are drawn with).
static func spec(id: String) -> Dictionary:
	if _scaled.has(id):
		return _scaled[id]
	var s: Dictionary = SPECS.get(id, {}).duplicate(true)
	var k := size_scale(id)
	if k != 1.0 and not s.is_empty():
		for key in SCALED_KEYS:
			if s.has(key):
				s[key] = float(s[key]) * k
		s.axles = [float(s.axles[0]) * k, float(s.axles[1]) * k]
		s.cam = [float(s.cam[0]) * k, float(s.cam[1]) * k]
	_scaled[id] = s
	return s


static func raw_spec(id: String) -> Dictionary:
	return SPECS.get(id, {})


static func size_scale(id: String) -> float:
	return 1.0 if String(SPECS.get(id, {}).get("kind", "")) in ["quad", "bike"] else CAR_SCALE


static func title(id: String) -> String:
	var s := spec(id)
	return "%s %s" % [s.get("make", ""), s.get("name", id)]


static func has_doors(id: String) -> bool:
	return spec(id).get("kind", "") not in ["quad", "bike"]


static func scene_path(id: String) -> String:
	return "res://scenes/vehicles/%s.scn" % id
