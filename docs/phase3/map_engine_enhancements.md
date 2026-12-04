# WanoMaps — map engine enhancements (Phase 03)

MapLibre stays the map engine; nothing was replaced or rewritten. The changes are inside the existing identify sheet and layer panel, with no new visual style.

## Identify sheet (tap on a WMP feature)

For a polygon in WGS 84 the sheet now shows:
- **Area · Perimeter** (P1): holes subtracted; ellipsoidal values that match QGIS.
- **Markers inside** (P2): count and up to 10 names; 0 is shown, not hidden.
- **Overlap with {other polygon}** (P4): when one tap hits two or more polygons, how many m² or ha of this one lie in each other, and what percentage of this one that is.
- **Geometry has errors: area may be wrong** (P3): a red line when a ring crosses or touches itself, or has fewer than 3 points. The source data is not changed.

The validity check and the overlaps run together in one background isolate (`compute`) before the sheet opens. A real 597,021-vertex polygon takes about 0.8 s on the PC; it never blocks drawing.

The details sheet of a polygon drawn in WanoMaps shows the same "Markers inside" row and the geometry warning.

## Layer panel (P7)

- **Opacity.** Every WMP layer and every imported file has an opacity button next to its switch. It opens a slider from 10 to 100 %.
  - The map changes live through `setLayerProperties`, computed from the values at 100 % (kept in `BuiltStyle.fadeBase`), so repeated changes do not compound.
  - The same opacity goes into every style build: a rebuilt map and **the printed PDF show what the screen shows**. After printing, when the style is swapped back, the opacity is applied again.
  - It lasts for the session, like layer visibility.
- **Order of imported files.**
  - Listed top-first ("top of the list is drawn on top"), as the WMP layer tree already was. Before, the list was in the opposite order to drawing.
  - Moved with up and down buttons in the opacity row.
  - Saved in each file's `overlay.json` (`draw_order`), so it lasts after a restart. New imports go on top.
  - Applied when the panel closes. MapLibre (maplibre_gl 0.28) cannot move a layer, so the map is rebuilt in the new order, and the camera position is handed over so the view does not jump.
- PDF maps stay below the project layers and vector files above them, as before. Their order among themselves can be changed.

## Not changed

- WMP layer order: it is Builder's drawing order, as in the package.
- Basemaps, data layers (Map Intelligence) and their own opacity controls.

## Known limits

- When the map is rebuilt for a new order while zoomed out below about zoom 8, the view can come back slightly closer, because a new map starts at zoom 8.
- Opacity given as a style expression is left unchanged (none exists in our styles or Builder's today).
