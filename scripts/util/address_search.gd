class_name AddressSearch
extends Node
## Finds a place in the city from what the player typed (the options menu's
## Go to box): a street address or a place's name, looked up with the city's
## own address search (NYC Planning Labs GeoSearch: every address in the five
## boroughs, free, no key); a ZIP code on its own, with OpenStreetMap's
## (Nominatim; GeoSearch has none); or a latitude and longitude ("40.7484,
## -73.9857", with a comma or a space), straight away. Both services let browsers
## ask (CORS). One search at a time: a new one cancels the last.

signal found(world_position: Vector3, label: String)
signal failed(message: String)

const GEOSEARCH_URL := "https://geosearch.planninglabs.nyc/v2/search?size=1&text="
const NOMINATIM_URL := "https://nominatim.openstreetmap.org/search?country=us&format=jsonv2&limit=1&postalcode="
const TIMEOUT := 10.0
const WEB_TIMEOUT := 30.0
## HTTPRequest needs several rendered frames to finish a web response, so
## its timer can expire even after the browser has downloaded the body.
## Time the fetch itself and let the browser handle response decompression.
const WEB_LOOKUP := """
window.nycAddressLookup = {
	start(url, timeoutMs, complete) {
		let canceled = false;
		let cancelActive;
		function attempt(isRetry) {
			const controller = new AbortController();
			const started = performance.now();
			const deadline = started + timeoutMs;
			let timer = setTimeout(() => checkDeadline(true), timeoutMs);

			function checkDeadline(allowGrace) {
				// A response can land while a long render blocks the JS callbacks.
				const received = performance.getEntriesByName(url, 'resource').some(
					entry => entry.startTime >= started && entry.responseEnd > 0);
				if (received) return;
				// Resource timing may be unavailable, for example if its buffer is full.
				if (allowGrace && performance.now() - deadline > 250) {
					timer = setTimeout(() => checkDeadline(false), 2000);
					return;
				}
				controller.abort();
			}

			cancelActive = () => {
				clearTimeout(timer);
				controller.abort();
			};
			fetch(url, { signal: controller.signal })
				.then(async response => [response.status, response.ok ? await response.text() : ''])
				.catch(() => [0, ''])
				.then(([status, body]) => {
					clearTimeout(timer);
					if (canceled) return;
					if (!isRetry && (status === 0 || status === 408 || status >= 500)) {
						const retry = setTimeout(() => attempt(true), 1000);
						cancelActive = () => clearTimeout(retry);
						return;
					}
					complete(status, body);
				});
		}
		attempt(false);
		return {
			cancel() {
				canceled = true;
				cancelActive();
			}
		};
	}
};
"""

var _request: HTTPRequest
var _web_lookup: JavaScriptObject
var _web_request: JavaScriptObject
var _web_completed: JavaScriptObject
var _zip := false
var _lat_lon := RegEx.create_from_string("^\\s*(-?\\d+(?:\\.\\d+)?)(?:\\s*,\\s*|\\s+)(-?\\d+(?:\\.\\d+)?)\\s*$")
var _zip_code := RegEx.create_from_string("^\\s*(\\d{5})(?:-\\d{4})?\\s*$")


func _ready() -> void:
	if Device.is_web():
		JavaScriptBridge.eval(WEB_LOOKUP, true)
		_web_lookup = JavaScriptBridge.get_interface("nycAddressLookup")
		_web_completed = JavaScriptBridge.create_callback(_on_web_completed)
		return
	_request = HTTPRequest.new()
	_request.timeout = TIMEOUT
	_request.request_completed.connect(_on_completed)
	add_child(_request)


func _exit_tree() -> void:
	cancel()


## Discards the pending result when the player edits or leaves the form.
func cancel() -> void:
	if _web_request:
		_web_request.cancel()
		_web_request = null
	if _request:
		_request.cancel_request()


func search(text: String) -> void:
	cancel()
	text = text.strip_edges()
	if text.is_empty():
		failed.emit("Type an address first.")
		return
	var pair := _lat_lon.search(text)
	if pair:
		found.emit(Geo.to_world(pair.get_string(1).to_float(), pair.get_string(2).to_float()), text)
		return
	var zip := _zip_code.search(text)
	_zip = zip != null
	var url := NOMINATIM_URL + zip.get_string(1) if _zip else GEOSEARCH_URL + text.uri_encode()
	if Device.is_web():
		if _web_lookup:
			_web_request = _web_lookup.start(url, WEB_TIMEOUT * 1000.0, _web_completed)
		else:
			_lookup_failed("browser interface unavailable")
		return
	# Nominatim asks to be told who's asking. The browser sends the page's referrer.
	var headers := PackedStringArray(["User-Agent: NYCHeroes (https://nycheroes.party)"])
	if _request.request(url, headers) != OK:
		failed.emit("Couldn't look that up.")


func _on_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_lookup_failed("result %d, HTTP %d" % [result, code])
		return
	_read_match(body.get_string_from_utf8())


func _on_web_completed(args: Array) -> void:
	_web_request = null
	var code := int(args[0])
	if code != 200:
		_lookup_failed("browser fetch, HTTP %d" % code)
		return
	_read_match(str(args[1]))


func _lookup_failed(details: String) -> void:
	push_warning("Address lookup failed (%s)." % details)
	failed.emit("Couldn't reach address search. Try again.")


func _read_match(text: String) -> void:
	var place := parse_nominatim(text) if _zip else parse_geosearch(text)
	if place.is_empty():
		failed.emit("Couldn't find that in New York City.")
	else:
		found.emit(Geo.to_world(place.lat, place.lon), place.label)


## {lat, lon, label} of GeoSearch's best match (a GeoJSON FeatureCollection),
## or {} without one.
static func parse_geosearch(text: String) -> Dictionary:
	var data = _json(text)
	if typeof(data) != TYPE_DICTIONARY or typeof(data.get("features")) != TYPE_ARRAY or data.features.is_empty():
		return {}
	var feature: Dictionary = data.features[0]
	var where: Array = feature.get("geometry", {}).get("coordinates", [])
	if where.size() < 2:
		return {}
	var properties: Dictionary = feature.get("properties", {})
	var label := str(properties.get("name", properties.get("label", "")))
	if properties.has("borough"):
		label += ", " + str(properties.borough)
	return {"lat": float(where[1]), "lon": float(where[0]), "label": label}


## {lat, lon, label} of Nominatim's first result (a JSON array), or {}.
static func parse_nominatim(text: String) -> Dictionary:
	var data = _json(text)
	if typeof(data) != TYPE_ARRAY or data.is_empty() or typeof(data[0]) != TYPE_DICTIONARY:
		return {}
	var place: Dictionary = data[0]
	if not place.has("lat") or not place.has("lon"):
		return {}
	var parts := str(place.get("display_name", "")).split(", ")
	return {"lat": str(place.lat).to_float(), "lon": str(place.lon).to_float(), "label": ", ".join(parts.slice(0, 2))}


## The JSON in `text`, or null (quietly: a busy server answers with a web page).
static func _json(text: String) -> Variant:
	var json := JSON.new()
	return json.data if json.parse(text) == OK else null
