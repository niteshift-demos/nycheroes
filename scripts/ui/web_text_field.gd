class_name WebTextField
extends Node
## On touch screens in the browser: a real HTML text box laid over a LineEdit
## while that's on screen, so a tap on it brings up the phone's own keyboard.
## (Godot's experimental virtual keyboard focuses a hidden text box a frame
## after the tap, which iOS ignores: browsers only open the keyboard for a box
## focused during the tap itself.) What's typed goes to the LineEdit, in
## capitals unless `capitals` is off; Enter (the keyboard's Go) submits it.
## One box serves every WebTextField: show one LineEdit with one at a time.
## `clip` (a ScrollContainer, say) keeps the box inside it: the part of the
## box outside the clip's rectangle isn't drawn or tappable, and a LineEdit
## scrolled right out of it hides the box. The box has an accessible name
## (`accessible_name`, else the placeholder) and is out of the tab order while
## hidden.

const SETUP_JS := """
(function () {
	if (window.nycTextField) return;
	var el = document.createElement('input');
	el.type = 'text';
	el.autocomplete = 'off';
	el.spellcheck = false;
	el.setAttribute('autocapitalize', 'characters');
	el.setAttribute('autocorrect', 'off');
	el.setAttribute('enterkeyhint', 'go');
	el.tabIndex = -1;  // (out of the tab order until it's shown)
	el.style.cssText = 'position:absolute;display:none;z-index:20;box-sizing:border-box;margin:0;'
		+ 'padding:0 10px;border:1px solid rgba(255,255,255,0.35);border-radius:4px;outline:none;'
		+ 'background:#1d2029;color:#fff;font-family:sans-serif;text-transform:uppercase;'
		+ '-webkit-user-select:text;user-select:text;touch-action:manipulation';
	document.body.appendChild(el);
	var api = { el: el, onInput: null, onEnter: null, upper: true };
	api.show = function (x, y, w, h, fontSize, value, placeholder, maxLength, upper, label, top, right, bottom, left) {
		api.upper = upper !== false;
		el.style.textTransform = api.upper ? 'uppercase' : 'none';
		el.setAttribute('autocapitalize', api.upper ? 'characters' : 'words');
		el.style.left = x + 'px';
		el.style.top = y + 'px';
		el.style.width = w + 'px';
		el.style.height = h + 'px';
		el.style.fontSize = fontSize + 'px';
		el.placeholder = placeholder;
		el.setAttribute('aria-label', label || placeholder);
		// top, right, bottom and left: how far in the box is clipped, in px (-1: not at all).
		el.style.clipPath = top >= 0 ? 'inset(' + top + 'px ' + right + 'px ' + bottom + 'px ' + left + 'px)' : 'none';
		el.tabIndex = 0;
		el.maxLength = maxLength;
		if (el.style.display === 'none') el.value = value;
		el.style.display = 'block';
	};
	api.hide = function () {
		if (document.activeElement === el) el.blur();
		el.style.display = 'none';
		el.tabIndex = -1;
	};
	el.addEventListener('input', function () {
		if (api.upper) {
			var caret = el.selectionStart;
			el.value = el.value.toUpperCase();
			el.setSelectionRange(caret, caret);
		}
		if (api.onInput) api.onInput(el.value);
	});
	el.addEventListener('keydown', function (e) {
		if (e.key !== 'Enter') return;
		e.preventDefault();
		el.blur();
		if (api.onEnter) api.onEnter(el.value);
	});
	el.addEventListener('blur', function () {
		window.scrollTo(0, 0);
		var canvas = document.getElementById('canvas');
		if (canvas) canvas.focus();
	});
	window.nycTextField = api;
})();
"""

var line_edit: LineEdit
## Whether what's typed goes in capitals (room codes do; names don't).
var capitals := true
## The control whose rectangle the box must stay inside (see above).
var clip: Control
## What a screen reader calls the box; the placeholder when empty.
var accessible_name := ""

var _api: JavaScriptObject
var _input_callback: JavaScriptObject
var _enter_callback: JavaScriptObject
var _shown := false
var _shown_rect := Rect2()
var _shown_clip := Rect2()

static var _owner: WebTextField  # the one showing in the box


func _ready() -> void:
	JavaScriptBridge.eval(SETUP_JS, true)
	_api = JavaScriptBridge.get_interface("nycTextField")
	_input_callback = JavaScriptBridge.create_callback(_on_input)
	_enter_callback = JavaScriptBridge.create_callback(_on_enter)


func _exit_tree() -> void:
	if _api and _owner == self:
		_owner = null
		_api.hide()


func _process(_delta: float) -> void:
	if not line_edit.is_visible_in_tree():
		_hide_box()  # (unless another shows in it now)
		return
	# The LineEdit's box in CSS pixels: UI units, then screen pixels, then CSS.
	var to_screen := get_viewport().get_final_transform() * line_edit.get_global_transform_with_canvas()
	var rect := to_screen * Rect2(Vector2.ZERO, line_edit.size)
	var ratio := Device.pixel_ratio()
	rect = Rect2(rect.position / ratio, rect.size / ratio)
	var clip_rect := Rect2()
	if clip:
		var clip_screen := get_viewport().get_final_transform() * clip.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, clip.size)
		clip_rect = Rect2(clip_screen.position / ratio, clip_screen.size / ratio)
		if not rect.intersects(clip_rect):  # (scrolled out of sight)
			_hide_box()
			return
	if _shown and _owner == self and rect.is_equal_approx(_shown_rect) and clip_rect.is_equal_approx(_shown_clip):
		return
	_shown = true
	_shown_rect = rect
	_shown_clip = clip_rect
	# (The box is shared: what's typed in it is this one's while it shows.)
	_owner = self
	_api.onInput = _input_callback
	_api.onEnter = _enter_callback
	# 16 px or more, or iPhones zoom the page in on the box.
	var font_size := maxf(16.0, line_edit.get_theme_font_size("font_size") * to_screen.get_scale().y / ratio)
	var insets := [-1.0, -1.0, -1.0, -1.0]  # top, right, bottom, left
	if clip:
		insets = [maxf(clip_rect.position.y - rect.position.y, 0.0), maxf(rect.end.x - clip_rect.end.x, 0.0),
			maxf(rect.end.y - clip_rect.end.y, 0.0), maxf(clip_rect.position.x - rect.position.x, 0.0)]
	_api.show(rect.position.x, rect.position.y, rect.size.x, rect.size.y, font_size,
		line_edit.text, line_edit.placeholder_text, line_edit.max_length, capitals, accessible_name,
		insets[0], insets[1], insets[2], insets[3])


func _hide_box() -> void:
	if _shown:
		_shown = false
		if _owner == self:
			_owner = null
			_api.hide()


func _on_input(args: Array) -> void:
	line_edit.text = str(args[0])
	line_edit.caret_column = line_edit.text.length()
	# Setting `text` doesn't say so itself; whoever listens (to clear a
	# complaint, say) hears typing here as it hears it on a keyboard.
	line_edit.text_changed.emit(line_edit.text)


func _on_enter(args: Array) -> void:
	line_edit.text = str(args[0])
	line_edit.text_submitted.emit(line_edit.text)
