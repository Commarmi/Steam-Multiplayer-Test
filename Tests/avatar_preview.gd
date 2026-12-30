extends Node3D

const AVATAR := preload("res://Games/3D Shooter/Player/Avatar/Avatar.tscn")
const LABELS := ["Idle", "Walk", "Sprint", "Jump", "Fall", "Slide", "Wall L", "Wall R", "Double"]

func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("1b2339")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.52
	$Camera3D.environment = env
	for i in LABELS.size():
		var avatar = AVATAR.instantiate()
		add_child(avatar)
		avatar.position = Vector3((i - 2) * 1.85, 1.48, 0) if i < 5 else Vector3((i - 6.5) * 1.95, -1.22, 0)
		avatar.present(i, 7, PI + [0.0, 0.6, 1.1, 0.5, 0.8, 1.1, 0.0, 0.0, -0.4][i], false, i + 1)
		var label := Label3D.new()
		label.text = LABELS[i]
		label.position = avatar.position + Vector3.DOWN * 1.18
		label.font_size = 42
		label.outline_size = 0
		add_child(label)
	if "--capture" in OS.get_cmdline_user_args():
		for frame in 19:
			await RenderingServer.frame_post_draw
		var path := ProjectSettings.globalize_path("user://avatar.png")
		var result := get_viewport().get_texture().get_image().save_png(path)
		print(path, " ", error_string(result))
		get_tree().quit(result)
