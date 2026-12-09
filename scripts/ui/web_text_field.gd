class_name WebTextField
extends Node
## On touch screens in the browser: a real HTML text box laid over a LineEdit
## while that's on screen, so a tap on it brings up the phone's own keyboard.
## (Godot's experimental virtual keyboard focuses a hidden text box a frame
## after the tap, which iOS ignores: browsers only open the keyboard for a box
## focused during the tap itself.) What's typed goes to the LineEdit, in
## capitals unless `capitals` is off; Enter (the keyboard's Go) submits it
## and Esc gives `cancelled`; Tab gives `tabbed` (the page would otherwise take
## focus off the game, so whatever owns the box moves it on). The box is named for screen readers (`label`) and
## shows a focus ring.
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
	el.id = 'nyc-text-field';
	el.style.cssText = 'position:absolute;display:none;z-index:20;box-sizing:border-box;margin:0;'
		+ 'padding:0 10px;border:1px solid rgba(255,255,255,0.35);border-radius:4px;outline:none;'
		+ 'background:#1d2029;color:#fff;font-family:sans-serif;text-transform:uppercase;'
		+ '-webkit-user-select:text;user-select:text;touch-action:manipulation';
	// The outline is off (the canvas's edge would cut it); this ring is
	// drawn inside the box, as visible as the game's own focus box.
	var style = document.createElement('style');
	style.textContent = '#nyc-text-field:focus{border-color:#fff!important;box-shadow:inset 0 0 0 2px #e63232}';
	document.head.appendChild(style);
	document.body.appendChild(el);
	var api = { el: el, onInput: null, onEnter: null, onCancel: null, onTab: null, upper: true };
	// (A moment later: from a Tab keydown, the browser's own move of focus would come after.)
	api.focus = function () { setTimeout(function () { el.focus(); }, 0); };
	api.show = function (x, y, w, h, fontSize, value, placeholder, maxLength, upper, label, reset) {
		el.setAttribute('aria-label', label || placeholder || 'Text');
		api.upper = upper !== false;
		el.style.textTransform = api.upper ? 'uppercase' : 'none';
		el.setAttribute('autocapitalize', api.upper ? 'characters' : 'words');
		el.style.left = x + 'px';
		el.style.top = y + 'px';
		el.style.width = w + 'px';
		el.style.height = h + 'px';
		el.style.fontSize = fontSize + 'px';
		el.placeholder = placeholder;
		el.maxLength = maxLength;
		// A new owner starts from its own text; the same one moving keeps what's typed.
		if (reset || el.style.display === 'none') el.value = value;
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
		// An Enter that confirms an IME's composition (Japanese, Chinese,
		// Korean keyboards) isn't a submit; keyCode 229 is Safari's way of
		// saying so.
		if (e.isComposing || e.keyCode === 229) return;
		if (e.key === 'Tab' && api.onTab) {
			e.preventDefault();
			el.blur();
			if (api.onTab) api.onTab(e.shiftKey);
			return;
		}
		if (e.key === 'Escape') {
			e.preventDefault();
			el.blur();
			if (api.onCancel) api.onCancel();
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

signal cancelled
## Tab (backwards: with Shift) was pressed in the box, when `handles_tab`; it
## has let go of focus.
signal tabbed(backwards: bool)

var line_edit: LineEdit
## Whether what's typed goes in capitals (room codes do; names don't).
var capitals := true
## What a screen reader calls the box (the placeholder when empty).
var label := ""
## Whether Tab in the box is passed on (`tabbed`) instead of left to the
## browser, which would move focus off the game. Only for boxes whose owner
## has somewhere to take it.
var handles_tab := false

var _api: JavaScriptObject
var _input_callback: JavaScriptObject
var _enter_callback: JavaScriptObject
var _cancel_callback: JavaScriptObject
var _tab_callback: JavaScriptObject
var _shown := false
var _shown_rect := Rect2()

static var _owner: WebTextField  # the one showing in the box


func _ready() -> void:
	JavaScriptBridge.eval(SETUP_JS, true)
	_api = JavaScriptBridge.get_interface("nycTextField")
	_input_callback = JavaScriptBridge.create_callback(_on_input)
	_enter_callback = JavaScriptBridge.create_callback(_on_enter)
	_cancel_callback = JavaScriptBridge.create_callback(_on_cancel)
	_tab_callback = JavaScriptBridge.create_callback(_on_tab)
	# (Godot's own keyboard box would take the focus back from ours.)
	line_edit.virtual_keyboard_enabled = false
	# Tabbing to the LineEdit (the game's focus) lands in the box showing over it.
	line_edit.focus_entered.connect(_focus_box)


func _exit_tree() -> void:
	if _api and _owner == self:
		_owner = null
		_api.hide()


func _process(_delta: float) -> void:
	if not line_edit.is_visible_in_tree():
		if _shown:
			_shown = false
			if _owner == self:  # (unless another shows in it now)
				_owner = null
				_api.hide()
		return
	# The LineEdit's box in CSS pixels: UI units, then screen pixels, then CSS.
	var to_screen := get_viewport().get_final_transform() * line_edit.get_global_transform_with_canvas()
	var rect := to_screen * Rect2(Vector2.ZERO, line_edit.size)
	var ratio := Device.pixel_ratio()
	rect = Rect2(rect.position / ratio, rect.size / ratio)
	if _shown and _owner == self and rect.is_equal_approx(_shown_rect):
		return
	_shown = true
	_shown_rect = rect
	# (The box is shared: what's typed in it is this one's while it shows.)
	var new_owner := _owner != self
	_owner = self
	_api.onInput = _input_callback
	_api.onEnter = _enter_callback
	_api.onCancel = _cancel_callback
	_api.onTab = _tab_callback if handles_tab else null
	# 16 px or more, or iPhones zoom the page in on the box.
	var font_size := maxf(16.0, line_edit.get_theme_font_size("font_size") * to_screen.get_scale().y / ratio)
	_api.show(rect.position.x, rect.position.y, rect.size.x, rect.size.y, font_size,
		line_edit.text, line_edit.placeholder_text, line_edit.max_length, capitals, label, new_owner)


func _on_input(args: Array) -> void:
	line_edit.text = str(args[0])
	line_edit.caret_column = line_edit.text.length()


func _on_enter(args: Array) -> void:
	line_edit.text = str(args[0])
	line_edit.text_submitted.emit(line_edit.text)


func _on_cancel(_args: Array) -> void:
	cancelled.emit()


func _on_tab(args: Array) -> void:
	tabbed.emit(bool(args[0]))


func _focus_box() -> void:
	if _shown and _owner == self:
		_hand_over.call_deferred()


## The LineEdit lets go (its editing would turn on Godot's IME box, which
## takes the browser's focus back every 100 ms), and the HTML box takes it.
func _hand_over() -> void:
	if _shown and _owner == self and line_edit.has_focus():
		line_edit.release_focus()
		_api.focus()
