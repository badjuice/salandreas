<p align="center"><img src="docs/logo.png" width="96" alt="Salandreas logo"></p>

<h1 align="center">Salandreas</h1>

<p align="center">Open-world prototype set in Espargos, Sal (Cape Verde), built with Godot 4.7.</p>

## Play

The baked world (~60 MB) isn't in git, so bake it once after cloning:

```bash
godot --headless --import
godot --headless --script res://tools/bake_world.gd
```

Then open the folder in Godot and press **F5**.

| Key | Action |
|---|---|
| WASD, mouse | Move, look |
| Shift / Alt | Sprint / walk |
| Space | Jump, vault, climb |
| C | Crouch, slide while running, dive in water |
| F | Get in or out of a vehicle |
| Right / left mouse | Aim / fire or punch |
| Middle mouse | Weapon wheel |
| M | Map |
| Tab | Dev menu (graphics, cheats, teleports) |
| F1 | Hide the on-screen help |

The HUD font is Pricedown if you put your own copy in `assets/fonts/` (see [CREDITS.md](CREDITS.md)).

## More

- [Development notes](docs/DEVELOPMENT.md): every control, how the world is built from map data, vehicles, traffic, weapons, tests.
- [CHANGELOG.md](CHANGELOG.md)
