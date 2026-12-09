class_name LandmarkCatalog
## Stable save IDs and WGS84 placements for the citywide token hunt. Heights
## are meters above sea level for aerial targets. A null height places the
## token just above the first solid city surface at the coordinates.

# ID: [latitude, longitude, height, landmark name, pickup fact].
const SITES := {
	# Manhattan
	"empire": [40.748440, -73.985665, 460.0, "Empire State Building", "The original mast was designed as a mooring point for airships."],
	"chrysler": [40.75162, -73.97536, 332.0, "Chrysler Building", "Its stainless-steel spire was assembled inside the tower and hoisted into place."],
	"liberty": [40.689188, -74.044541, 98.0, "Statue of Liberty", "The original torch is now displayed in the Statue of Liberty Museum."],
	"one_wtc": [40.71306, -74.01338, 550.0, "One World Trade Center", "Its height of 1,776 feet refers to the year of American independence."],
	"times_square": [40.75787, -73.98562, null, "Times Square", "Longacre Square was renamed in 1904 after The New York Times moved here."],
	"bethesda": [40.77391, -73.97085, null, "Bethesda Terrace", "The Angel of the Waters celebrates the arrival of fresh water from the Croton Aqueduct."],
	"bow_bridge": [40.77560, -73.97323, null, "Bow Bridge", "The cast-iron bridge gets its name from its graceful curve, like an archer’s bow."],
	"belvedere": [40.77945, -73.96912, null, "Belvedere Castle", "The castle’s name means “beautiful view” in Italian."],
	"reservoir": [40.78584, -73.95886, null, "Central Park Reservoir", "The reservoir was named for Jacqueline Kennedy Onassis in 1994."],
	"grand_central": [40.75274, -73.97716, null, "Grand Central Terminal", "The constellations on its ceiling are painted in reverse orientation."],
	"library": [40.75330, -73.98170, null, "New York Public Library", "The lions on Fifth Avenue are named Patience and Fortitude."],
	"flatiron": [40.74105, -73.98962, null, "Flatiron Building", "The building takes its name from its resemblance to a clothes iron."],
	"rockefeller": [40.75868, -73.97876, null, "30 Rockefeller Plaza", "The tower opened in 1933 as the RCA Building."],
	"woolworth": [40.71237, -74.00840, null, "Woolworth Building", "Its Gothic details earned the tower the nickname “Cathedral of Commerce.”"],
	"washington_square": [40.73118, -73.99710, null, "Washington Square", "The marble arch replaced a temporary arch built for Washington’s inauguration centennial."],
	"battery": [40.70344, -74.01683, null, "Castle Clinton", "The old harbor fort later served as an immigration station and an aquarium."],
	"guggenheim": [40.78300, -73.95890, null, "Guggenheim Museum", "Frank Lloyd Wright designed its gallery around a continuous spiral ramp."],
	"met": [40.77944, -73.96335, null, "Metropolitan Museum of Art", "The museum moved to its Central Park home in 1880."],
	"un": [40.74935, -73.96756, null, "United Nations Headquarters", "The General Assembly held its first meeting at this site in 1952."],
	"vessel": [40.75396, -74.00200, 53.0, "Vessel", "The honeycomb structure is built from 154 interconnecting flights of stairs."],
	# Brooklyn and the East River
	"brooklyn_tower": [40.7041035, -73.9943545, 90.0, "Brooklyn Bridge", "Its granite towers were built with pointed arches inspired by Gothic architecture."],
	"manhattan_tower": [40.7051158, -73.9894365, 108.0, "Manhattan Bridge", "The bridge carries subway tracks as well as roadways and paths."],
	"williamsburg_tower": [40.7127579, -73.9694585, 101.0, "Williamsburg Bridge", "Its main span was the longest of any suspension bridge when it opened in 1903."],
	"grand_army": [40.67396, -73.97011, null, "Grand Army Plaza", "Grand Army Plaza marks the beginning of Eastern Parkway."],
	"prospect_boathouse": [40.66076, -73.96465, null, "Prospect Park Boathouse", "The boathouse overlooks the Lullwater, a long, narrow part of Prospect Park Lake."],
	"fort_greene": [40.69142, -73.97531, null, "Fort Greene Park", "The Prison Ship Martyrs Monument honors Americans who died aboard British prison ships."],
	"pier_two": [40.69954, -73.99977, null, "Brooklyn Bridge Park", "Pier 2 was once used for cargo and now has courts and other recreation spaces."],
	"wonder_wheel": [40.57407, -73.97913, 51.0, "Wonder Wheel", "Sixteen of its twenty-four cars slide along curved tracks as the wheel turns."],
	"parachute": [40.572968, -73.984397, 85.0, "Parachute Jump", "The ride stood at the 1939 World’s Fair before moving to Coney Island."],
	"cyclone": [40.57430, -73.97771, null, "Coney Island Cyclone", "The wooden roller coaster first opened in 1927."],
	# Queens
	"unisphere": [40.74640, -73.84508, 49.0, "Unisphere", "Three rings around the globe commemorate the early orbits of the Space Age."],
	"ny_pavilion": [40.74452, -73.84452, null, "New York State Pavilion", "The Tent of Tomorrow was built for the 1964 World’s Fair."],
	"queensboro": [40.7550719, -73.9503566, 115.0, "Queensboro Bridge", "The cantilever bridge passes over Roosevelt Island on its way to Queens."],
	"hell_gate": [40.781499, -73.920641, 73.0, "Hell Gate Bridge", "Its steel arch carries a railway across the East River."],
	"gantry": [40.74420, -73.95931, null, "Gantry Plaza State Park", "The gantries once transferred railroad freight between barges and the shore."],
	"astoria_park": [40.77797, -73.92373, null, "Astoria Park", "Its outdoor pool opened in 1936 and hosted Olympic swimming trials."],
	"museum_moving_image": [40.75627, -73.92388, null, "Museum of the Moving Image", "The museum occupies a former building of the Astoria movie studio."],
	"jacob_riis": [40.56750, -73.87035, null, "Jacob Riis Park", "The oceanfront park is named for a photographer and reformer."],
	# The Bronx
	"yankee": [40.82965, -73.92620, null, "Yankee Stadium", "The current ballpark opened in 2009, just north of the original."],
	"high_bridge": [40.84234, -73.93054, 44.5, "High Bridge", "The bridge carried Croton Aqueduct water into Manhattan."],
	"bronx_zoo": [40.85032, -73.87672, null, "Bronx Zoo", "The zoo opened in 1899 as the New York Zoological Park."],
	"botanical_garden": [40.86365, -73.88243, null, "New York Botanical Garden", "The Enid A. Haupt Conservatory is a Victorian-style glasshouse."],
	"van_cortlandt": [40.89130, -73.89667, null, "Van Cortlandt House", "This fieldstone house was built in 1748 and is the oldest surviving building in the Bronx."],
	"orchard_beach": [40.86712, -73.79264, null, "Orchard Beach", "The crescent-shaped beach was created with fill in the 1930s."],
	"edgar_allan_poe": [40.86505, -73.89414, null, "Poe Cottage", "Edgar Allan Poe spent the last years of his life in this farmhouse."],
	# Staten Island
	"st_george": [40.64348, -74.07300, null, "St. George Ferry Terminal", "The Staten Island Ferry route connects St. George to Whitehall in Manhattan."],
	"snug_harbor": [40.64524, -74.10129, null, "Snug Harbor", "The campus was founded as a retirement home for sailors."],
	"fort_wadsworth": [40.60545, -74.05553, null, "Fort Wadsworth", "Its fortifications guarded the Narrows, the entrance to New York Harbor."],
	"verrazzano": [40.6040556, -74.0525057, 219.0, "Verrazzano-Narrows Bridge", "The two towers lean slightly farther apart at the top because the Earth curves."],
	"conference_house": [40.50252, -74.25291, null, "Conference House", "A peace conference took place here during the American Revolution in 1776."],
}


## Converts the horizontal location with the same projection as city tiles.
static func world_position(id: String) -> Vector3:
	var site: Array = SITES[id]
	var at := Geo.to_world(site[0], site[1])
	if site[2] != null:
		at.y = site[2]
	return at
