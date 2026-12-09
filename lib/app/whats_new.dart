/// What the app does and what changed in each version, shown under Settings → About. English text
/// is the key for the Indonesian translation (i18n_id_data.dart).
library;

enum NoteKind {
  added('New'),
  improved('Improved'),
  fixed('Fixed');

  const NoteKind(this.label);
  final String label;
}

class Release {
  const Release(this.version, this.title, this.notes);
  final String version, title;
  final List<(NoteKind, String)> notes;
}

const kTagline = 'Map the field. Read the land.';

const kAppSummary = 'WanoMaps is a field map for plantation, forestry and environmental work. It opens your '
    'company maps (WMP from WanoMaps Builder, PDF maps, GeoJSON, KML/KMZ, GPX, MBTiles) offline, and adds live '
    'environmental data for the place you stand on.';

/// What the app can do, one line each.
const kFeatures = [
  'Offline maps: WMP projects, georeferenced PDF maps and imported GIS files, with layers, legends and labels.',
  'GPS: your position and direction, markers with photos, measuring distance and area, drawing, and track recording with elevation.',
  'Map intelligence: fire hotspots (NASA FIRMS), rain now, monthly rainfall, land cover, weather forecast and hillshade.',
  'Government maps: hydrogeology, PIPPIB, forest concessions (PBPH) and mining permits with company names.',
  'Tap the map to read every data layer at that point.',
  'Print to a georeferenced PDF with title, legend, scale, grid and north arrow.',
  'Export markers, drawings and tracks to GPX, KML, KMZ and GeoJSON.',
  'English and Bahasa Indonesia.',
];

const kReleases = [
  Release('0.26.2', 'Fixes from a full check', [
    (NoteKind.fixed, 'A photo deleted while editing a marker no longer leaves a broken photo after Save; photos can now be opened in a new marker before it is saved.'),
    (NoteKind.fixed, 'Weather alerts could switch themselves off when turned on while GPS was running; the alert file is now written safely and read at most once a minute.'),
    (NoteKind.fixed, 'A weak signal could leave place search or routing waiting forever; a broken connection now gives a clear message, also in Indonesian.'),
  ]),
  Release('0.26.1', 'Quick guide as a tutorial', [
    (NoteKind.improved, 'Quick guide is now a step-by-step tutorial with a moving illustration for each step.'),
  ]),
  Release('0.26.0', 'Voice guidance and automatic rerouting', [
    (NoteKind.added, 'Settings: Help (quick guide, introduction, online help) and Legal (license agreement, third-party attributions).'),
    (NoteKind.added, 'Voice guidance: distance left (500 m … 100 m), the next turn left or right, and the arrival are spoken with the voice of the phone, also with the screen locked. Mute it in the route panel.'),
    (NoteKind.added, 'Off the route? A new route from where you are is found automatically, like Google Maps.'),
    (NoteKind.added, 'The panel shows the next turn and how far it is.'),
  ]),
  Release('0.25.0', 'Navigation with time and distance left, even with the screen locked', [
    (NoteKind.added, 'Route navigation: press Start after Go. Distance and time left count down as you move, with the arrival time. Off the route? Reroute from where you are.'),
    (NoteKind.fixed, 'Route and track keep running with the screen locked; the map catches up at once when you open it again instead of replaying every GPS fix.'),
    (NoteKind.fixed, 'Entering a coordinate far away no longer leaves the map blank for a moment: the map jumps there, and the keyboard no longer resizes the map.'),
    (NoteKind.added, 'Battery optimisation hint: some phones stop GPS when the screen is locked. You can allow WanoMaps to run without it.'),
  ]),
  Release('0.24.2', 'Print maps without internet', [
    (NoteKind.fixed, 'Print map (PDF) works without internet: online basemaps and layers are left out, your data, PDF maps and offline basemaps are printed. Before, it waited and then failed.'),
  ]),
  Release('0.24.1', 'Alerts that follow you, if you allow it', [
    (NoteKind.added, 'You choose where weather alerts are for: wherever you are (location allowed all the time) or where you last opened WanoMaps.'),
  ]),
  Release('0.24.0', 'Weather tab, air quality and weather alerts', [
    (NoteKind.added, 'Weather map in the Weather tab: radar (last hour, animated), satellite clouds, wind with arrows that show where it blows, temperature, rain in the next 24 hours, thunderstorm potential and waves. Each with a colour legend; tap the map for the value.'),
    (NoteKind.improved, 'Marker symbols fold away: the category default is used unless you pick another, and symbol groups open only when needed.'),
    (NoteKind.added, 'Add photos to a marker while editing it: with the WanoMaps stamp camera or from the gallery.'),
    (NoteKind.added, 'Weather has its own tab: the forecast where you are, with a large card for now, the next 24 hours and the next days.'),
    (NoteKind.added, 'Air quality in the Weather tab: US AQI with advice for working outdoors, the next 24 hours and PM2.5, PM10, ozone, NO2 and SO2 (Copernicus CAMS model).'),
    (NoteKind.added, 'Weather alerts: a notification when a thunderstorm, heavy rain, strong heat or bad air is expected in the next hours where your phone is. Switch them on in the Weather tab.'),
    (NoteKind.improved, 'The fire hotspots card opens the map with hotspots switched on. New animations on the fire and weather cards.'),
  ]),
  Release('0.23.0', 'Your maps stay on top, one app for the field', [
    (NoteKind.improved, 'Data layers such as rainfall, land cover and aquifers are now drawn below your project and imported files, so they no longer hide your maps. Layers & legend has a new Data layers list to move each one on top or below.'),
    (NoteKind.added, 'Start screen cards for fire hotspots, weather and rain, and land and water: everything you can check in WanoMaps.'),
    (NoteKind.improved, 'The photo stamp uses the WanoMaps look: a green card with a gold edge, the title in bold, then date, place and coordinates.'),
    (NoteKind.fixed, 'Discover map titles follow the app language.'),
  ]),
  Release('0.22.0', 'Discover maps on demand, map scale you can type', [
    (NoteKind.improved, 'Discover maps download when you open them (about 1 MB each), so the app stays small however many maps are added. Downloaded maps can be removed.'),
    (NoteKind.improved, 'Discover maps: the whole area is visible, standard map scales (1:100.000, 1:250.000, 1:1.000.000 …), heights in metres above sea level, house and town symbols, topographic line styles and the names of seas and straits.'),
    (NoteKind.added, 'The map shows its scale as 1:n under the scale bar. Tap it to type a scale; pinching changes it too. Printing uses this scale.'),
    (NoteKind.improved, 'Printed maps use the Discover look: cream paper, gold frame and a serif title.'),
    (NoteKind.improved, 'Start screen cards match their titles: Discover shows its maps, Camera a viewfinder with the real time and position, Basemap the four map types side by side, and the map for where you are uses its regency outline.'),
    (NoteKind.fixed, 'When a government data server does not answer, the message now says the problem is on their side.'),
  ]),
  Release('0.21.0', 'Atlas-style Discover maps and live start screen', [
    (NoteKind.added, 'Discover: village maps for every regency and city of East Kalimantan (21 maps in total).'),
    (NoteKind.improved, 'Discover maps have a new atlas-style layout: shaded relief, coloured elevation, a title panel with an inset map, and a scale bar and north arrow.'),
    (NoteKind.improved, 'The start screen cards show map imagery: Discover, camera, where you are, and the satellite, terrain and topographic basemaps.'),
    (NoteKind.fixed, 'Tapping a basemap on the start screen now switches the map to it right away.'),
  ]),
  Release('0.20.1', 'Village and district boundaries in Discover', [
    (NoteKind.added, 'Discover: new A3 village map of Kutai Timur (all villages named, coloured by district).'),
    (NoteKind.improved, 'Every Discover map now shows district (kecamatan) and village boundaries from BPS (via OCHA HDX, CC BY-IGO).'),
    (NoteKind.fixed, 'Roads & rivers switches stay on after you turn them on, and the Discover map shows its map frames and pins.'),
  ]),
  Release('0.20.0', 'Start screen, Discover maps, timestamp camera, roads & rivers', [
    (NoteKind.improved, 'New start screen: basemap, Discover and camera, with moving map cards. Export, polygon from points and Map intelligence stay in Maps.'),
    (NoteKind.added, 'Discover: 11 ready-made A3 maps of East Kalimantan (province and every regency/city), nearest first, searchable and shown on a map; add one to the map or read it.'),
    (NoteKind.added, 'Timestamp camera: date, time, coordinates and place printed on the photo, kept as a marker on the map.'),
    (NoteKind.added, 'Roads & rivers from OpenStreetMap as separate layers (main roads, small roads, big rivers, small rivers): off until you switch them on, and each can sit on top of or below the project.'),
    (NoteKind.fixed, 'Lowering the opacity of a project layer no longer turns its areas black.'),
    (NoteKind.improved, 'New colours: Forest Green, Sage, Ivory and Harvest Gold.'),
    (NoteKind.improved, 'Export my data is also under More on the map.'),
  ]),
  Release('0.19.0', 'Home screen, labels, export choices, polygon from points', [
    (NoteKind.added, 'Home screen with the main tasks; the map is one tap away.'),
    (NoteKind.fixed, 'Markers, drawings and measurements no longer disappear when you open a WMP: they are kept on the phone for every project.'),
    (NoteKind.added, 'Layers: show, hide or fade the whole project at once.'),
    (NoteKind.added, 'Roads from OpenStreetMap drawn over the project, so a WMP no longer hides them (online, can be switched off).'),
    (NoteKind.added, 'Labels on the map for drawings, markers and tracks; polygons show their area (e.g. 1.00 ha), also on printed PDF maps. Switch them off under Layers.'),
    (NoteKind.improved, 'Export: choose by type, by date or item by item, and see exactly what goes into the file before saving.'),
    (NoteKind.added, 'Polygon from points: markers checked in the field become one area; points far from the others are left out and listed.'),
    (NoteKind.added, 'Map intelligence: surface water history and seasonality (JRC) and 100-year flood hazard (GloFAS model).'),
  ]),
  Release('0.18.0', 'Phase 04: new look, area report, fire trend', [
    (NoteKind.improved, 'New look: calmer colours, one type scale and the same panels, tags and empty states on every screen, in light and dark mode.'),
    (NoteKind.improved, 'Map: buttons grouped into three small controls; print, zoom to data and clean map are under the More button.'),
    (NoteKind.improved, 'Map intelligence: area and period first, categories with icons, clearer dataset details.'),
    (NoteKind.added, 'Area report for any polygon: fire detections inside and within 1 km and 5 km, monthly rainfall over it, and its elevation and slope, each with source and time.'),
    (NoteKind.added, 'Fire detections per day, with high- and low-confidence counts.'),
    (NoteKind.added, 'Workspace (was Library): shortcuts to the last map, open file and Map intelligence; search and sort projects; recent field activity.'),
    (NoteKind.fixed, 'The "On map" and "Favourites" filters in Map intelligence had no visible label.'),
  ]),
  Release('0.17.0', 'Phase 03: area, overlap, UTM print grid, own fields', [
    (NoteKind.added, 'Tap a project polygon to see its area and perimeter (holes subtracted, checked against QGIS).'),
    (NoteKind.added, 'Polygons list the markers inside them.'),
    (NoteKind.added, 'Where project polygons overlap, the details show how much of each lies in the other.'),
    (NoteKind.added, 'A warning appears when a polygon has geometry errors, because its area may be wrong.'),
    (NoteKind.added, 'Printed maps can carry a UTM grid with the zone written on the sheet.'),
    (NoteKind.added, 'Markers and drawings can have your own fields (for example owner or permit number); they are exported too.'),
    (NoteKind.added, 'Layer panel: opacity for project layers and imported files, and imported files can be moved up and down.'),
    (NoteKind.improved, 'KML and KMZ exports now include area, perimeter and length, like GeoJSON.'),
  ]),
  Release('0.16.3', 'Signed with the WanoMaps release key', [
    (NoteKind.improved, 'First version signed with the official WanoMaps key. Older test versions must be uninstalled once (export your markers and tracks first); later updates install normally.'),
  ]),
  Release('0.16.2', 'Clearer data status and sign-out', [
    (NoteKind.fixed, 'Land cover now says "no data" when its server does not answer, instead of showing an empty map.'),
    (NoteKind.fixed, 'Signing out without internet no longer shows an error; you are signed out on this phone.'),
    (NoteKind.improved, 'The privacy note no longer mentions Google sign-in while it is switched off.'),
  ]),
  Release('0.16.1', 'Phase 02: photo elevation, print legend, checked data sources', [
    (NoteKind.added, 'Photos can show the GPS elevation on the stamp (Settings, off by default; GPS height is rough).'),
    (NoteKind.fixed, 'Two photos taken in the same second no longer overwrite each other.'),
    (NoteKind.fixed, 'A printed map no longer lists a government layer in the legend or credits when its server sent nothing.'),
  ]),
  Release('0.16.0', 'Phase 02 start: safer import, less battery, honest data', [
    (NoteKind.improved, 'Sign-in uses email only for now; Google sign-in comes back when it is ready.'),
    (NoteKind.improved, 'The map stops checking the internet connection while the app is in the background (screen off, track recording): less battery and data.'),
    (NoteKind.fixed, 'A project package with errors is no longer installed, and no longer replaces a good copy of the same project.'),
    (NoteKind.fixed, 'A broken answer from a data provider no longer replaces the last good data kept for offline use.'),
    (NoteKind.fixed, 'About listed shapefiles, which the app cannot open yet; the list now names only formats that work.'),
  ]),
  Release('0.15.3', 'Safer project import, tracks kept, honest fire data', [
    (NoteKind.fixed, 'A damaged or hostile .wmp file could delete data on the phone during import; such files are now refused.'),
    (NoteKind.fixed, 'A track recorded while the app was closed by the phone showed 0 m; its distance and points are restored from the saved GPS points.'),
    (NoteKind.fixed, 'Fire detections: when some satellites could not be downloaded, the app said "no detections"; it now says data is missing.'),
  ]),
  Release('0.15.2', 'Clear warning when a government map server fails', [
    (NoteKind.improved, 'Government maps: when the server does not answer or refuses, the layer pill turns red with "no data", so an empty map is not read as "nothing here".'),
    (NoteKind.improved, 'The app names itself with its real version to the data services.'),
  ]),
  Release('0.15.1', 'PIPPIB period II, layer order, Google sign-in in the app', [
    (NoteKind.added, 'Draw a data layer below your own maps: in the layer details, switch on "Draw below my maps" to put it under your WMP layers and imported files (above PDF maps). Also on the exported map.'),
    (NoteKind.improved, 'PIPPIB now shows 2026 period II (Kepmen Kehutanan No. 9336 Tahun 2026), from the Ministry of Forestry geoportal.'),
    (NoteKind.improved, "Google sign-in uses the phone's own Google account sheet instead of a browser page."),
    (NoteKind.improved, "What's new shows only the latest version."),
    (NoteKind.improved, 'Oil palm permits and HGU / oil palm cover are paused for now.'),
    (NoteKind.fixed, 'Fire detections could not be switched on when signed out.'),
    (NoteKind.fixed, 'Printed legend: PDF maps are no longer listed by their file name.'),
  ]),
  Release('0.14.0', 'Company names on permit maps, track elevation, clean map view', [
    (NoteKind.added, 'Company names on forest concession, mining and oil palm permit maps; switch them off in the layer details. They are printed on the exported map too.'),
    (NoteKind.added, 'Track elevation: lowest and highest point, climb and descent, and an elevation profile for every saved track.'),
    (NoteKind.added, 'Hide all buttons with one tap to look at the whole map; tap again to bring them back.'),
    (NoteKind.added, 'A new animated opening screen with the WanoMaps logo.'),
    (NoteKind.added, 'A small WanoMaps logo on printed maps.'),
    (NoteKind.improved, 'About now explains what the app does and what each update changed. Settings are grouped more clearly; "Advanced" is now "Own basemap server".'),
    (NoteKind.improved, 'Government maps load in larger tiles: fewer requests to slow servers.'),
    (NoteKind.fixed, 'Print grid: every grid line is labelled in full degrees, minutes and seconds.'),
    (NoteKind.fixed, 'PIPPIB did not appear: the 2026 period II service draws almost nothing yet, so the app shows period I (revision), from zoom 5.'),
    (NoteKind.fixed, 'Flood-prone areas removed: the service did not draw reliably.'),
  ]),
  Release('0.13.0', 'Government thematic maps and a grouped catalogue', [
    (NoteKind.added, 'Hydrogeology (aquifer productivity and lithology), PIPPIB, forest concessions PBPH (HTI/HPH), mining permits and oil palm permits. Tap to read the official record.'),
    (NoteKind.added, 'The app opens on the map after a short screen with the logo; new app icon.'),
    (NoteKind.improved, 'The data catalogue is grouped by category in sections that fold open.'),
    (NoteKind.improved, 'Every dataset description, limitation and legend is translated to Bahasa Indonesia.'),
  ]),
  Release('0.12.0', 'Data at a point, legends, tidier print', [
    (NoteKind.added, 'Tap the map to read monthly rainfall, land cover and rain now at that point, also above the attributes of your own features.'),
    (NoteKind.added, 'Legends and transparency for each data layer, opened from its pill on the map.'),
    (NoteKind.improved, 'Printed map: automatic title from the layers shown, class legends, tidier information panel, no map engine logo.'),
  ]),
  Release('0.11.0', 'Monthly rainfall, print to PDF, compass', [
    (NoteKind.added, 'Monthly rainfall (CHIRPS): total or compared with normal.'),
    (NoteKind.added, 'Print the map to a georeferenced PDF (A4/A3).'),
    (NoteKind.added, 'Compass mode: the map turns with the direction you face.'),
  ]),
  Release('0.10.0', 'Land cover, rain and weather', [
    (NoteKind.added, 'Land cover 10 m by year, rain from satellites, and a weather forecast for the map centre.'),
  ]),
  Release('0.9.0', 'Photos with place names, marker symbols', [
    (NoteKind.added, 'Place name written on marker photos; picture symbols for markers.'),
  ]),
  Release('0.8.0', 'Marker photos', [
    (NoteKind.added, 'Photos on markers with their coordinates; more Indonesian text.'),
  ]),
  Release('0.7.0', 'Bahasa Indonesia and GPS direction', [
    (NoteKind.added, 'Bahasa Indonesia, a GPS direction arrow and smooth GPS movement.'),
  ]),
];
