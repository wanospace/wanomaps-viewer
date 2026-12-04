# WanoMaps — Phase 05 recommendations

## 1. Must do first

1. **Physical phone checks.** These are open since Phase 02. Add the Phase 03 and Phase 04 items:
   - area report timing
   - the new map controls outdoors
   - dark mode in sunlight
   - the offline report
2. **Owner settings still open:** the Supabase Redirect URL, leaked-password protection, and keystore backups.

## 2. Environmental intelligence

3. **Small backend for keyed sources** (for example a Supabase Edge Function). Keys stay on the server. Each value is returned with its dates and quality. This unlocks:
   - **NDVI** from cloud-masked Sentinel-2, per polygon and period, with acquisition dates and cloud-free share (`vegetation_landcover_intelligence.md`)
   - **land-cover shares** per polygon from the Esri image service
   - **daily and weekly rainfall** from IMERG (needs an Earthdata login)
   - a longer **fire history** (FIRMS archive with a map key)
4. **Flood:** add BNPB InaRISK as a "Modelled" reference layer if BNPB agrees to app use. Do not build a terrain-only flood map from SRTM (`flood_water_intelligence.md`).
5. **Spatial index** for very large polygons: a grid over the edges, or the GeoPackage R-tree. This lifts the 50-million-pair cap on fire distances and the 20-million-pair cap on overlaps.
6. **Area report for imported polygons** (KML, GeoJSON). It needs an identify sheet for imported files.
7. **Export the area report** as PDF or CSV, with its sources and times. This makes it shareable.

## 3. UI/UX

8. **Maximum content width** on tablets, and a two-pane layout (map + sheet side by side) in landscape.
9. **Settings subpages:** move them into panels like the main settings page.
10. **Remember layer opacity and visibility per project** (Phase 03 item 8, still open).
11. **Print preview frame** on the map (Phase 03 item 6, still open).

## Not recommended

- An AI assistant for the statistics. The figures must stay deterministic.
- A web dashboard. That is a later phase in the brief.
