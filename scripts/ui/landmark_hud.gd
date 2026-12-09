class_name LandmarkHud
extends Control
## Shows personal token progress, a nearby hint and a short landmark fact.
## Word-wrapped cards stay readable without blocking touch input.

const FACT_TIME := 7.0
const GOLD := Color("#ffe095")

var hunt: LandmarkHunt
var _counter: Label
var _hint: Label
var _card: PanelContainer
var _title: Label
var _fact: Label
var _time_left := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var stack := VBoxContainer.new()
	stack.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	stack.grow_horizontal = Control.GROW_DIRECTION_BOTH
	stack.grow_vertical = Control.GROW_DIRECTION_BEGIN
	stack.offset_top = -78.0
	stack.offset_bottom = -78.0
	stack.add_theme_constant_override("separation", 7)
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stack)

	var counter_panel := _panel()
	counter_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_counter = _label(18, GOLD)
	counter_panel.add_child(_counter)
	_update_count()

	_hint = _label(16, GOLD)
	_hint.text = "Token nearby • Move through it to collect"
	_hint.hide()
	stack.add_child(_hint)

	_card = _panel()
	stack.add_child(_card)
	var lines := VBoxContainer.new()
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lines.add_theme_constant_override("separation", 4)
	_card.add_child(lines)
	_title = _label(21, GOLD)
	lines.add_child(_title)
	_fact = _label(17, Color("#f6f6fa"))
	_fact.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lines.add_child(_fact)
	_card.hide()
	stack.add_child(counter_panel)
	resized.connect(_fit_card)
	_fit_card()
	hunt.picked_up.connect(_on_pickup)


func _process(delta: float) -> void:
	_time_left = maxf(0.0, _time_left - delta)
	_card.visible = _time_left > 0.0
	_card.modulate.a = minf(_time_left * 2.0, 1.0)
	_hint.visible = hunt.token_nearby and not _card.visible


func _on_pickup(title: String, fact: String) -> void:
	_update_count()
	_title.text = title
	_fact.text = fact
	_time_left = FACT_TIME


func _update_count() -> void:
	_counter.text = "Landmark tokens   %d / %d" % [hunt.count(), LandmarkCatalog.SITES.size()]


func _fit_card() -> void:
	_card.custom_minimum_size.x = minf(444.0, maxf(size.x - 32.0, 0.0))


func _panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.05, 0.055, 0.09, 0.94)
	background.border_color = Color(0.96, 0.72, 0.34, 0.7)
	background.set_border_width_all(1)
	background.set_corner_radius_all(8)
	background.content_margin_left = 14
	background.content_margin_right = 14
	background.content_margin_top = 7
	background.content_margin_bottom = 7
	panel.add_theme_stylebox_override("panel", background)
	return panel


func _label(font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0.04, 0.04, 0.07, 0.85))
	label.add_theme_constant_override("outline_size", 4)
	return label
