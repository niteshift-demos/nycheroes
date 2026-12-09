class_name RaceCourse
extends RefCounted
## One ring-race course: a start beacon and a chain of rings through the city,
## the last of them the finish. Everything is in world meters (see
## WorldOrigin: scene position + offset), so a course doesn't care where the
## floating origin is. Rings are placed from latitude and longitude (Geo) at
## altitudes above sea level that clear the rooftops around them; RingRace
## lifts any ring that turns out to sit inside a building (the city's
## collision isn't known until its tile has loaded).

## A ring's radius (m): wide, because swinging and super speed are loose.
const RING_RADIUS := 16.0
## The start beacon's radius (m); standing or flying inside it starts the race.
const START_RADIUS := 18.0

## Kept in the saved personal bests and over the network.
var id := ""
var title := ""
## A line for the HUD when the start is near: what the course is.
var blurb := ""
## The start beacon (world position, its base's altitude).
var start := Vector3.ZERO
## Ring centers in the order they're flown; the last is the finish.
var rings := PackedVector3Array()
var radius := RING_RADIUS
## Average speeds (m/s) over the whole route that earn each medal: bronze is
## well above steady flight's cruise (33 m/s), gold needs the boost nearly all the way
## (a flight straight through every ring manages about 140).
var medal_speeds := [50.0, 80.0, 115.0]


## The courses, in the order the HUD lists them.
static func all() -> Array[RaceCourse]:
	var courses: Array[RaceCourse] = []
	courses.append(_midtown())
	courses.append(_brooklyn_bridge())
	courses.append(_central_park())
	courses.append(_downtown())
	return courses


static func find(course_id: String) -> RaceCourse:
	for course in all():
		if course.id == course_id:
			return course
	return null


## Times Square to the Empire State Building's spire, by way of Bryant Park,
## Herald Square and Madison Square Park.
static func _midtown() -> RaceCourse:
	var course := RaceCourse.new()
	course.id = "midtown"
	course.title = "Times Square to Empire State"
	course.blurb = "Over Bryant Park and Herald Square, up the Empire State's spire"
	course.start = _at(40.7600, -73.9840, 12.0)  # up Seventh Avenue: the hero's start is no beacon
	course.rings = PackedVector3Array([
		_at(40.7536, -73.9832, 150.0),  # Bryant Park
		_at(40.7497, -73.9880, 190.0),  # Herald Square
		_at(40.7425, -73.9881, 170.0),  # Madison Square Park
		_at(40.7440, -73.9860, 340.0),  # climbing back
		_at(40.7484, -73.9857, 480.0),  # over the Empire State's mast
	])
	return course


## Across the Brooklyn Bridge along its deck: over the Manhattan tower, along
## the main span, over the Brooklyn tower and out over Brooklyn Heights. The
## rings are placed on the line through the towers (OpenStreetMap's tower
## positions, as tools/citygen/bridges.py has them).
static func _brooklyn_bridge() -> RaceCourse:
	var course := RaceCourse.new()
	course.id = "brooklyn"
	course.title = "Brooklyn Bridge Run"
	course.blurb = "Over both granite towers and along the main span"
	var manhattan := _at(40.7072684, -73.9983348, 0.0)
	var brooklyn := _at(40.7041035, -73.9943545, 0.0)
	var along := (brooklyn - manhattan).normalized()
	course.start = manhattan - along * 380.0
	course.start.y = 30.0
	course.rings = PackedVector3Array([
		manhattan - along * 150.0 + Vector3(0.0, 85.0, 0.0),
		manhattan + Vector3(0.0, 115.0, 0.0),
		manhattan + along * 243.0 + Vector3(0.0, 90.0, 0.0),
		brooklyn + Vector3(0.0, 115.0, 0.0),
		brooklyn + along * 300.0 + Vector3(0.0, 100.0, 0.0),
		brooklyn + along * 700.0 + Vector3(0.0, 80.0, 0.0),
	])
	return course


## Round Central Park: Grand Army Plaza, Sheep Meadow, the Great Lawn, the
## Reservoir, Harlem Meer, the Met and back to the Plaza.
static func _central_park() -> RaceCourse:
	var course := RaceCourse.new()
	course.id = "park"
	course.title = "Central Park Loop"
	course.blurb = "Sheep Meadow, the Reservoir, Harlem Meer and home"
	course.start = _at(40.7645, -73.9737, 12.0)
	course.rings = PackedVector3Array([
		_at(40.7712, -73.9774, 90.0),  # Sheep Meadow
		_at(40.7790, -73.9690, 110.0),  # the Ramble's lake
		_at(40.7855, -73.9627, 140.0),  # the Reservoir
		_at(40.7966, -73.9524, 120.0),  # Harlem Meer
		_at(40.7880, -73.9560, 130.0),  # Conservatory Garden's side
		_at(40.7794, -73.9632, 110.0),  # the Met
		_at(40.7678, -73.9742, 100.0),  # the Pond
		_at(40.7650, -73.9737, 90.0),  # Grand Army Plaza
	])
	course.medal_speeds = [55.0, 85.0, 120.0]
	return course


## The tip of Manhattan: Battery Park, up Broadway's canyon past Wall Street
## and the Woolworth Building to the top of One World Trade Center.
static func _downtown() -> RaceCourse:
	var course := RaceCourse.new()
	course.id = "downtown"
	course.title = "Downtown Canyon Climb"
	course.blurb = "Wall Street's canyon, the Woolworth Building, One World Trade's tip"
	course.start = _at(40.7033, -74.0170, 6.0)
	course.rings = PackedVector3Array([
		_at(40.7060, -74.0115, 120.0),  # Bowling Green
		_at(40.7075, -74.0095, 170.0),  # the Wall Street canyon
		_at(40.7108, -74.0075, 200.0),  # Broadway
		_at(40.7123, -74.0083, 260.0),  # the Woolworth Building
		_at(40.7127, -74.0134, 580.0),  # above One World Trade Center
	])
	return course


## A world position for a latitude and longitude, at an altitude.
static func _at(lat: float, lon: float, altitude: float) -> Vector3:
	var position := Geo.to_world(lat, lon)
	position.y = altitude
	return position


## The points the race goes through, start first.
func route() -> PackedVector3Array:
	var points := PackedVector3Array([start])
	points.append_array(rings)
	return points


## How far the route is from the start through every ring (m).
func length() -> float:
	var points := route()
	var total := 0.0
	for i in points.size() - 1:
		total += points[i].distance_to(points[i + 1])
	return total


## The direction the course goes through ring `index`: between the way in and
## the way out, so the ring faces the player.
func normal(index: int) -> Vector3:
	var before := start if index == 0 else rings[index - 1]
	var come := (rings[index] - before).normalized()
	if index >= rings.size() - 1:
		return come
	var go := (rings[index + 1] - rings[index]).normalized()
	var through := come + go
	return through.normalized() if through.length() > 0.01 else come


## 0 for no medal, 1 bronze, 2 silver, 3 gold, for a finishing time (s).
func medal(time: float) -> int:
	if time <= 0.0:
		return 0
	var speed := length() / time
	var earned := 0
	for i in medal_speeds.size():
		if speed >= medal_speeds[i]:
			earned = i + 1
	return earned


## Whether `position` (world) is inside the start beacon: close beside it and
## not far below or above its tall beam.
func in_start(position: Vector3) -> bool:
	var flat := Vector2(position.x - start.x, position.z - start.z)
	return flat.length() <= START_RADIUS and position.y >= start.y - 30.0 and position.y <= start.y + 220.0
