class_name CrimeSites
extends RefCounted
## Finds grounded fight sites from the city's streamed sidewalk, storefront,
## signpost and driving geometry. Positions and chase paths are in world meters.

enum Kind { MUGGING, ROBBERY, CHASE }

const TITLES := ["Mugging in progress", "Storefront robbery", "Car chase"]
const NEAR := 85.0
const FAR := 215.0
const CHASE_LENGTH := 63.0
const STREET_NAMES := "res://assets/signs/street_names.txt"

var _names := PackedStringArray()


## Corner blades from the same physical post share a position in the tiles.
## Read just the two prop ranges of interest from the type-sorted surface.
static func read_landmarks(props: Dictionary, world_offset: Vector3) -> Dictionary:
	var positions: PackedVector3Array = props.positions
	if positions.is_empty():
		return {}
	var uv2: PackedVector2Array = props.uv2
	var uv: PackedVector2Array = props.uv
	var columns := Image.create_from_data(2, positions.size(), false, Image.FORMAT_RF, uv2.to_byte_array())
	var types := columns.get_region(Rect2i(0, 0, 1, positions.size())).get_data().to_float32_array()
	var signs := {}
	var shops := PackedVector3Array()
	var kind := CityTileDecoder.PROP_STREET_SIGN
	for k in range(types.bsearch(kind - 0.5), types.bsearch(kind + 0.5)):
		var variant := roundi(uv[k].x)
		if variant % 4 > CityTileDecoder.STREET_SIGN_BLADE:
			continue
		var point := positions[k] + world_offset
		var ids: Vector2i = signs.get(point, Vector2i(-1, -1))
		ids[variant % 4] = (variant >> 2) * 1024 + roundi(uv[k].y)
		signs[point] = ids
	kind = CityTileDecoder.PROP_SHOP_SIGN
	for k in range(types.bsearch(kind - 0.5), types.bsearch(kind + 0.5)):
		shops.append(positions[k] + world_offset)
	return {signs = signs, shops = shops}


## Returns a site (including the cross streets and optional scripted driving
## route) or an empty dictionary if the loaded streets can't support this call.
func find(city: CityStreamer, center: Vector3, kind: Kind, preferred: Vector3 = Vector3.INF) -> Dictionary:
	if _names.is_empty():
		for line in FileAccess.get_file_as_string(STREET_NAMES).split("\n"):
			_names.append(line.get_slice("\t", 0))
	var corners: Array[Dictionary] = []
	var shops := PackedVector3Array()
	var roads: Array[PackedVector3Array] = []
	for tile in city.crime_tiles_near(center, FAR + 65.0):
		var landmarks: Dictionary = tile.landmarks
		for point: Vector3 in landmarks.signs:
			var ids: Vector2i = landmarks.signs[point]
			if ids.x >= 0 and ids.y >= 0 and ids.x != ids.y and maxi(ids.x, ids.y) < _names.size():
				if _flat_distance(center, point) <= FAR + 55.0:
					corners.append({point = point, names = "%s & %s" % [_names[ids.y], _names[ids.x]]})
		shops.append_array(landmarks.shops)
		if kind == Kind.CHASE:
			roads.append_array(tile.roads)
	corners.shuffle()
	if preferred.is_finite():
		corners.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return _flat_distance(a.point, preferred) < _flat_distance(b.point, preferred))

	for corner in corners:
		var at: Vector3 = corner.point
		var distance := _flat_distance(at, center)
		if distance < NEAR - 45.0 or distance > FAR + 45.0:
			continue
		var lanes := city.lanes_near(at, 55.0)
		var site := {}
		var route := PackedVector3Array()
		match kind:
			Kind.MUGGING:
				site = _sidewalk(lanes, at, 15.0)
			Kind.ROBBERY:
				site = _storefront(lanes, shops, at)
			Kind.CHASE:
				route = _chase_route(roads, at)
				if not route.is_empty():
					site = _sidewalk(lanes, route[-1], 16.0)
		if site.is_empty():
			continue
		var point: Vector3 = site.point
		distance = _flat_distance(center, point)
		if distance < NEAR or distance > FAR or not city.has_collision_at(point):
			continue
		var ground := city.ground_height_at(point, 1.5)
		if is_nan(ground) or absf(ground - point.y) > 1.5:
			continue
		site.point = Vector3(point.x, ground, point.z)
		site.names = corner.names
		site.kind = kind
		site.route = route
		return site
	return {}


static func _storefront(lanes: Array[PackedVector3Array], shops: PackedVector3Array, corner: Vector3) -> Dictionary:
	var nearest := 48.0
	var site := {}
	for shop in shops:
		var distance := _flat_distance(shop, corner)
		if distance >= nearest or absf(shop.y - corner.y) > 5.0:
			continue
		var sidewalk := _sidewalk(lanes, shop, 11.0)
		if not sidewalk.is_empty():
			site = sidewalk
			nearest = distance
	return site


static func _sidewalk(lanes: Array[PackedVector3Array], target: Vector3, radius: float) -> Dictionary:
	var result := {}
	var best := radius
	for lane in lanes:
		for k in range(1, lane.size()):
			var a := lane[k - 1]
			var b := lane[k]
			var tangent := b - a
			tangent.y = 0.0
			if tangent.length_squared() < 0.001:
				continue
			var along := clampf((target - a).dot(tangent) / tangent.length_squared(), 0.0, 1.0)
			var point := a.lerp(b, along)
			var distance := _flat_distance(point, target)
			if distance < best and absf(point.y - target.y) <= 5.0:
				best = distance
				result = {point = point, direction = tangent.normalized()}
	return result


## A short pursuit down a real driving lane, ending just before the corner.
static func _chase_route(roads: Array[PackedVector3Array], corner: Vector3) -> PackedVector3Array:
	for lane in roads:
		if lane.size() < 2 or _flat_distance(lane[-1], corner) > 26.0 or absf(lane[-1].y - corner.y) > 5.0:
			continue
		var length := 0.0
		for k in range(lane.size() - 1, 0, -1):
			var segment := lane[k].distance_to(lane[k - 1])
			if length + segment >= CHASE_LENGTH:
				var route := PackedVector3Array([lane[k].lerp(lane[k - 1], (CHASE_LENGTH - length) / segment)])
				route.append_array(lane.slice(k))
				return route
			length += segment
	return PackedVector3Array()


static func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
