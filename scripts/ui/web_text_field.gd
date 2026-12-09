class_name WebTextField
extends Node
## On touch screens in the browser: a real HTML text box laid over a LineEdit
## while that's on screen, so a tap on it brings up the phone's own keyboard.
## (Godot's experimental virtual keyboard focuses a hidden text box a frame
## after the tap, which iOS ignores: browsers only open the keyboard for a box
## focused during the tap itself.) What's typed goes to the LineEdit, in
## capitals unless `capitals` is off; Enter (the keyboard's Go) submits it.
## One box serves every WebTextField: show one LineEdit with one at a time.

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
	el.style.cssText = 'position:absolute;display:none;z-index:20;box-sizing:border-box;margin:0;'
		+ 'padding:0 10px;border:1px solid rgba(255,255,255,0.35);border-radius:4px;outline:none;'
		+ 'background:#1d2029;color:#fff;font-family:sans-serif;text-transform:uppercase;'
		+ '-webkit-user-select:text;user-select:text;touch-action:manipulation';
	document.body.appendChild(el);
	var api = { el: el, onInput: null, onEnter: null, upper: true };
	api.show = function (x, y, w, h, fontSize, value, placeholder, maxLength, upper, name, clip) {
		api.upper = upper !== false;
		el.style.textTransform = api.upper ? 'uppercase' : 'none';
		el.setAttribute('autocapitalize', api.upper ? 'characters' : 'words');
		el.style.left = x + 'px';
		el.style.top = y + 'px';
		el.style.width = w + 'px';
		el.style.height = h + 'px';
		el.style.fontSize = fontSize + 'px';
		el.style.clipPath = clip;
		el.placeholder = placeholder;
		el.setAttribute('aria-label', name || placeholder);
		el.maxLength = maxLength;
		if (el.style.display === 'none') el.value = value;
		el.style.display = 'block';
	};
	api.hide = function () {
		if (document.activeElement === el) el.blur();
		el.style.display = 'none';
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
		if (e.isComposing) return;
		if (e.key === 'Escape' && api.onCancel) {
			e.preventDefault();
			api.onCancel();
			return;
		}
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
## The scroll viewport, when the LineEdit is inside one. The browser input
## sits above the canvas and otherwise ignores Godot's clipping.
var clip_to: Control
## Optional Escape action for the owner of this field.
var cancel: Callable
## Whether what's typed goes in capitals (room codes do; names don't).
var capitals := true

var _api: JavaScriptObject
var _input_callback: JavaScriptObject
var _enter_callback: JavaScriptObject
var _cancel_callback: JavaScriptObject
var _focus_requested := false
var _shown_rect := Rect2()
var _shown_clip := ""

static var _owner: WebTextField  # the one showing in the box


func _ready() -> void:
	JavaScriptBridge.eval(SETUP_JS, true)
	_api = JavaScriptBridge.get_interface("nycTextField")
	_input_callback = JavaScriptBridge.create_callback(_on_input)
	_enter_callback = JavaScriptBridge.create_callback(_on_enter)
	if cancel.is_valid():
		_cancel_callback = JavaScriptBridge.create_callback(func(_args: Array) -> void: cancel.call())


## Focus the browser input once its LineEdit has been laid out and scrolled into view.
func focus() -> void:
	_focus_requested = true
	_sync_overlay()


func _exit_tree() -> void:
	_hide()


func _process(_delta: float) -> void:
	_sync_overlay()


func _sync_overlay() -> void:
	if not line_edit.is_visible_in_tree():
		_focus_requested = false
		_hide()
		return
	# The LineEdit's box in CSS pixels: UI units, then screen pixels, then CSS.
	var viewport_transform := get_viewport().get_final_transform()
	var to_screen := viewport_transform * line_edit.get_global_transform_with_canvas()
	var rect := to_screen * Rect2(Vector2.ZERO, line_edit.size)
	var ratio := Device.pixel_ratio()
	var clip := ""
	if clip_to:
		var viewport_rect := (viewport_transform * clip_to.get_global_transform_with_canvas()
			* Rect2(Vector2.ZERO, clip_to.size))
		var visible_rect := rect.intersection(viewport_rect)
		if not visible_rect.has_area():
			_hide()
			return
		clip = "inset(%fpx %fpx %fpx %fpx)" % [
			(visible_rect.position.y - rect.position.y) / ratio, (rect.end.x - visible_rect.end.x) / ratio,
			(rect.end.y - visible_rect.end.y) / ratio, (visible_rect.position.x - rect.position.x) / ratio]
	rect = Rect2(rect.position / ratio, rect.size / ratio)
	if _owner == self and rect.is_equal_approx(_shown_rect) and clip == _shown_clip and not _focus_requested:
		return
	_shown_rect = rect
	_shown_clip = clip
	# (The box is shared: what's typed in it is this one's while it shows.)
	_owner = self
	_api.onInput = _input_callback
	_api.onEnter = _enter_callback
	_api.onCancel = _cancel_callback
	# 16 px or more, or iPhones zoom the page in on the box.
	var font_size := maxf(16.0, line_edit.get_theme_font_size("font_size") * to_screen.get_scale().y / ratio)
	_api.show(rect.position.x, rect.position.y, rect.size.x, rect.size.y, font_size,
		line_edit.text, line_edit.placeholder_text, line_edit.max_length, capitals, line_edit.accessibility_name, clip)
	if _focus_requested:
		_focus_requested = false
		_api.el.focus()
		_api.el.select()


func _hide() -> void:
	if _owner == self:
		_owner = null
		_api.hide()


func _on_input(args: Array) -> void:
	line_edit.text = str(args[0])
	line_edit.caret_column = line_edit.text.length()
	line_edit.text_changed.emit(line_edit.text)


func _on_enter(args: Array) -> void:
	line_edit.text = str(args[0])
	line_edit.text_submitted.emit(line_edit.text)
