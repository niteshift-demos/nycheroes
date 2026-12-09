extends Node
## Renders the touch screen's menus at a phone's size and saves a picture, for
## looking at fit and clipping (needs a display, e.g. under xvfb-run, with
## --rendering-driver opengl3). Not a pass/fail test.
## Run: xvfb-run -a godot --rendering-driver opengl3 --resolution 393x852 --path .
##   res://tests/touch_layout_preview.tscn -- --menu=options|coop --page=N
##   --insets=L,T,R,B --screenshot=ABSOLUTE_PATH


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Settings.use_file("user://touch_layout_preview.cfg")
	var insets := LaunchOptions.get_floats("insets")
	if insets.size() == 4:
		Device.simulated_safe_area = Vector4(insets[0], insets[1], insets[2], insets[3])
	var layer := Control.new()  # (like the game's HUD)
	add_child(layer)
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)  # (in the tree: sized to the window)
	var coop := CoopPanel.new()
	layer.add_child(coop)
	var options := OptionsPanel.new()
	layer.add_child(options)
	for panel: Control in [coop, options]:
		panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)  # (the scene sets this in the game)
	coop.use_touch_layout()
	options.use_touch_layout()
	await get_tree().process_frame
	if LaunchOptions.get_string("menu", "options") == "coop":
		coop.open()
	else:
		options.open()
		options._show_page(int(LaunchOptions.get_string("page", "0")))
	await get_tree().create_timer(1.0, true).timeout
	if LaunchOptions.has("debug"):
		print("layer ", layer.size, " coop ", coop.size, " anchors ", coop.anchor_right, " ", coop.anchor_bottom, " vp ", get_viewport().get_visible_rect().size)
		print("coop panel ", coop._panel.size, " min ", coop._panel.get_combined_minimum_size(), " pos ", coop._panel.position)
		for c in coop._column.get_children():
			print(c.name, " ", c.get_combined_minimum_size().x, " ", c.visible)
	RenderingServer.force_draw(false)
	var path := LaunchOptions.get_string("screenshot", "/tmp/touch_layout.png")
	get_viewport().get_texture().get_image().save_png(path)
	print("Saved ", path, " at ", coop.size)
	get_tree().quit()
