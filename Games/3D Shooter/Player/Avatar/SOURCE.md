# Runner

[Kenney — Animated Characters Protagonists 1.2](https://kenney.nl/assets/animated-characters-protagonists), [Creative Commons Zero 1.0](https://creativecommons.org/publicdomain/zero/1.0/). See the included `License.txt` from the download. Redistribution and modification are allowed; credit is optional.

`Runner.glb` combines `Models/GLB format/character-large.glb` with the named actions in `Animations/GLB format/{idle,walk,run,jump,crouch}.glb`. Only joint rotations and hip translations are retained, adjusting hip translations for Large and omitting targeting poses and control tracks. A vertex tint darkens boots and gloves. The game adds eyes, peer colours and procedural poses. The model faces +Z; `Avatar.tscn` turns it to Godot forward (-Z).

Run `Tests/avatar_preview.tscn` with F6 to review all states or pass `-- --capture` for a viewport PNG in `user://avatar.png`. Run `--headless --fixed-fps 60 --quit-after 600 --script res://Tests/avatar.gd` and check for `PASS avatar`.
