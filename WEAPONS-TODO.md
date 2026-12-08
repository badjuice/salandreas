# Weapons to do

Candidates for new weapons, taken from the icon sheets (in `~/Downloads`, Gemini-generated:
white icons with a black outline, which the game draws over each weapon's own colour). They
are grouped by GTA SA class: you carry one weapon of each class, and a second weapon of a class
has to be swapped for the first (F at the pickup). Nothing here is decided yet: which ones go
in, their names, and their numbers are still open.

Sheet references: **j45** = `Gemini_Generated_Image_j45icuj45icuj45i.jpeg`, **v8x** =
`Gemini_Generated_Image_v8xqa3v8xqa3v8xq.jpeg`, **qc4** = `Gemini_Generated_Image_qc4qs9qc4qs9qc4q.jpeg`;
rows and columns count from 0 (top left). `tools/icons.py` cuts them out (add the weapon to its
`PICK`); `--sheet j45` writes a labelled contact sheet to choose from.

## In the game (v0.18)

| Class | Weapon | Icon |
|---|---|---|
| Hand | Fists | qc4 r1c5 |
| Melee | Nightstick | drawn (`assets/ui/icons/nightstick.svg`) |
| Handgun | Pistol | j45 r0c0 |
| SMG | SMG | j45 r1c0 |
| Rifle | Assault Rifle | j45 r2c2 |
| Heavy | LMG | j45 r3c9 |
| Sniper | Sniper Rifle | j45 r3c0 |
| Thrown | Grenade | j45 r4c1 |
| Thrown | Molotov, Bottle, Calçada Stone | drawn (`assets/ui/icons/*.svg`) |

## Candidates

### Melee
- [ ] Baseball bat — v8x r0c0
- [ ] Knife — j45 r0c5 (or the bayonet, j45 r0c7)
- [ ] Machete / axe — j45 r0c6
- [ ] Spiked bat — qc4 r1c4
- [ ] (no icon yet) golf club, crowbar, brass knuckles, hammer, chainsaw — the colourful retro
      sheet has them but in another style; they'd need redrawing in white

### Handgun
- [ ] Heavy pistol (Desert Eagle-like) — j45 r0c1 / v8x r0c3
- [ ] Revolver — j45 r0c2 / v8x r0c4
- [ ] Silenced pistol — v8x r0c2
- [ ] Dual micro SMGs (SA's "Tec-9 / Uzi" class is SMG) — j45 r0c4

### Shotgun (a new class, as in SA)
- [ ] Pump shotgun — v8x r1c2
- [ ] Sawn-off — v8x r1c1
- [ ] Combat shotgun — v8x r1c7
- [ ] Double-barrel — v8x r1c0

### SMG
- [ ] Micro SMG (Uzi-like) — v8x r0c8 / j45 r1c9
- [ ] Tec-9-like — v8x r0c7
- [ ] Tommy gun — v8x r2c2
- [ ] P90-like — j45 r1c4

### Rifle
- [ ] M4-like carbine — j45 r2c1
- [ ] Bullpup (AUG / Tavor-like) — v8x r3c3, v8x r3c4
- [ ] Battle rifle (SCAR-like) — j45 r2c3

### Sniper
- [ ] Hunting rifle (SA's country rifle) — j45 r3c2
- [ ] Heavy sniper — j45 r3c1

### Heavy
- [ ] RPG — j45 r3c4
- [ ] Homing launcher — j45 r3c5
- [ ] Grenade launcher — j45 r3c7
- [ ] Minigun — j45 r3c8
- [ ] Flamethrower — v8x r4c7

### Thrown
- [ ] Satchel charge / C4 (with a detonator) — j45 r4c3
- [ ] Tear gas — (no white icon: retro sheet only)
- [ ] Throwing knife — j45 r4c4
- [ ] Proximity mine (claymore) — j45 r4c2

### Equipment / special (SA's "gift" and "special" classes)
- [ ] Flowers — v8x r4c9
- [ ] Riot shield (police at high stars?) — j45 r0c9
- [ ] Crossbow — j45 r0c8
- [ ] Camera, night vision, parachute, spray can, fire extinguisher — retro sheet only

## Questions for later
- Which of these, and how many per class?
- Fictional names (like the vehicles: "Nakato", "Brutus"...) or plain names ("Pump Shotgun")?
- The futuristic sheets (`Futuristic Weapon*.png`): a sci-fi set for later, or not at all?
- Should police get more than the nightstick and pistol at high stars (shotgun, SMG, rifle,
  riot shield)?
