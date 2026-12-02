# WMP Compatibility Audit — WanoMaps Viewer Milestone 0

| | |
|---|---|
| Date | 2026-12-02 |
| Builder audited | WanoMaps Builder **0.6.2** (`wanospace/wanomaps`, commit `e4b1a63`) |
| Format audited | WMP **0.1.0** |
| Sources inspected | `wanomaps_builder/core/export_engine.py` (writer), `core/style_converter.py` (styles), `core/offline_manager.py` (tiles), `formats/wmp_manifest.py`, `formats/wmp_reader.py`, `formats/mbtiles.py`, `formats/tile_math.py` (reference validators), `docs/wmp_specification.md`, `docs/schema/manifest.schema.json` |
| Real package inspected | `Builder.wmp` exported by the owner from a production project (7 layers, 2 033 features, 30.8 MB). Validated with the stdlib reference reader: **valid, 0 issues**. Client data are **not** copied into this repository. |

Rule for the Viewer: **follow this document and the Builder's reference reader** (`formats/wmp_reader.py`).
Where the two disagree with `wmp_specification.md`, the code and real packages win and the spec gets fixed in the Builder repo.

---

## 1. Archive structure (actual)

ZIP (ZIP64 allowed). Entry order and compression as written by `ExportEngine._write_zip`:

| Entry | Compression | Notes |
|---|---|---|
| `mimetype` | **stored**, first entry | exactly `application/vnd.wanomaps.project+zip` (ASCII, no newline) |
| `manifest.json` | deflate | UTF-8 JSON, the index of everything |
| `data/vectors.gpkg` | deflate | one GeoPackage holding **all** vector/table layers |
| `data/tiles/<tileset_uid>.mbtiles` | stored | raster offline tiles (only if the project has tilesets) |
| `styles/styles.json` | deflate | portable styles |
| `styles/icons/<sha256>.png` | stored | baked marker icons (SVG/raster markers) |
| `styles/qgis/<layer_uid>.qml` | deflate | native QGIS style — **Builder round-trip only, Viewer ignores** |
| `documents/<document_uid>.<ext>` | stored (pdf/images) | attached documents |
| `thumbnails/project.png` | stored | optional |
| `metadata/export_report.json` | deflate | audit info, Viewer may show it in "project info" |

Viewer requirements:
* Resolve every file **through the manifest** (`assets[]`, `layers[].source`, `documents[].asset`, `tilesets[].asset`, `project.thumbnail`). Never guess paths.
* Reject entry names that are absolute, contain `..`, `\` or `:` (zip-slip). Reference: `wmp_manifest.is_safe_path`.
* Do not extract the whole archive: GeoPackage and MBTiles must be extracted to app storage once (SQLite needs a real file); documents are streamed on demand.

## 2. Manifest schema (actual keys, real package)

Top level: `format` (`"wmp"`), `format_version` (`"0.1.0"`), `generator {name, version, platform}`, `project`, `crs`, `layers[]`, `layer_tree[]`, `legend`, `documents[]`, `tilesets[]`, `basemaps[]` (always empty in 0.1), `assets[]`, `extensions {}`.

* `project`: `uid`, `name`, `description`, `author`, `created_at`, `modified_at`, `exported_at` (RFC 3339 UTC, `Z`), `keywords[]`, `default_extent {west,south,east,north}` (degrees), optional `thumbnail`.
* `crs`: `{"storage": "EPSG:4326", "display": "EPSG:3857", "source_project": "<authid>"}` — storage is **always** EPSG:4326.
* `assets[]`: `{path, size, sha256, media_type}` for every entry except `mimetype` and `manifest.json`.

Versioning: refuse a different **major** version; accept higher minor and ignore unknown keys (`wmp_versioning.check_compatible`).

## 3. Spatial formats (actual)

| Data | Storage | Detail |
|---|---|---|
| Vector | GeoPackage 1.2+, table `l_<uid without hyphens>` | geometry column `geom`, SRS **4326**, R-tree index (`gpkg_rtree_index` extension), geometry types seen: `POINT`, `MULTIPOLYGON` (LINESTRING/MULTILINESTRING also possible), Z possible (`z=1`), M not written |
| Attribute table (no geometry) | same GeoPackage, `kind: "table"` | no style, no legend |
| Raster | **only** as pre-rendered MBTiles (EPSG:3857 PNG/JPEG, TMS rows) | `kind: "raster_tiles"` layer + `tilesets[]` entry; may be **sparse** (empty tiles not stored) |
| Documents | original files (PDF, images) | |

GeoPackage specifics the Dart reader must handle:
* **GeoPackage binary geometry header** (`GP`, version, flags, srs_id, optional envelope) followed by WKB.
* **Empty geometries**: features without geometry are written by GDAL as *empty* geometries (flags bit 4), not NULL — treat both as "no geometry" and keep the attributes.
* Columns: `fid` (INTEGER PK), `geom`, every schema field, plus **`wmp_fid`** (unique per export).
* Read-only access is enough. Plain SQLite works for reading; **writing** would fail because GDAL's R-tree triggers call `ST_*` functions.

## 4. Layer definitions (actual)

`layers[]` is in **drawing order bottom → top**. Real entry (keys):

```text
uid, name, description, kind, visible, source{asset, table}, source_crs, feature_count,
schema{fields[]}, feature_key, geometry_type, extent{west,south,east,north}, style, qgis_style
(+ optional label, min_zoom, max_zoom, attribution, license, documents[])
```

* `kind`: `vector` | `table` | `raster_tiles` (| `vector_tiles` reserved). Unknown kinds → show "unsupported layer" in the import report, never crash.
* `geometry_type`: `point` | `line` | `polygon` (multi-part implied).
* `feature_key`: field name, or `"wmp_fid"` when the author set none.
* `min_zoom`/`max_zoom`: web-mercator zoom limits derived from QGIS scale visibility.
* `layer_tree[]`: display order **top → bottom**, nodes `{type:"layer", layer:uid}` or `{type:"group", name, expanded, visible, children[]}`. Every layer appears exactly once. Effective visibility = layer visible AND all ancestor groups visible.
* `legend`: `{title, entries[{layer, label, description, visible, group, symbol | items[{label, symbol}]}]}`.

## 5. Styling (actual — `styles/styles.json`)

```text
{style_version:"0.1.0", units:"px", symbols{sym-N:{…}}, styles{style-<uid>:{…}}, labels{label-<uid>:{…}}}
```

* Units: logical pixels at 96 dpi (Builder converts mm ×3.7795, pt ×1.3333). Mobile: multiply by device pixel ratio as needed.
* Symbols: `marker` (`shape` circle/square/triangle/diamond/star/cross/x **or** `icon` PNG path, `size`, `fill`, `stroke`, `stroke_width`, `anchor`, `opacity`), `line` (`stroke`, `stroke_width`, `stroke_dash` [px array] | null, `cap`, `join`), `fill` (`fill`, `stroke`, `stroke_width`, `stroke_dash`).
* Colours `#RRGGBB` or `#RRGGBBAA` (**alpha last** — Flutter's `Color` wants ARGB; convert!).
* Renderers: `single {symbol}`, `categorized {field, classes[{value,label,symbol}], default?}`, `graduated {field, ranges[{min,max,label,symbol}]}`, `rule_based {rules[{filter, label, symbol, else?}]}`; every style has `opacity` (layer opacity).
* Rule filters: JSON arrays `["==",field,value]`, `!=,<,<=,>,>=`, `["in",field,[…]]`, `!in`, `["has",field]` (not NULL), `!has`, `["all",…]`, `["any",…]`, `["none",…]`; `filter:null` = always; `else:true` = fallback. All matching rules draw.
* Labels: `{field, font_family, font_size(px), color, buffer{color,width}?, placement point|line|polygon}`. Expression/rule-based labels are **not exported** (Builder reports them).
* This filter grammar is close to MapLibre style expressions → translation is mechanical (§11).

## 6. Attributes (actual)

`schema.fields[]`: `{name, type, alias|null, visible, order, role?}`.
* `type`: `string | integer | real | boolean | date | datetime | time | binary | json`. Real package uses `string, integer, real, datetime`.
* Storage: datetime as ISO text (`2025-07-17T00:00:00Z`), date `YYYY-MM-DD`, boolean 0/1, NULL stays NULL (verified exactly by Builder QA tests).
* Popup rules: show only `visible` fields, ordered by `order`, label = `alias` or `name`; `role: title` → popup header, `subtitle` → second line, `image`/`link` → URL rendering. Hidden fields are present in data (search may use them).

## 7. Document associations (actual)

`documents[]`: `{uid, asset, file_name, media_type, title, category, document_number, issuing_authority, issued_date, source, verification_status, verification_note, links[]}`; links: `{target:"project"}`, `{target:"layer", layer}`, `{target:"feature", layer, key}` where `key` is the **string value of the layer's `feature_key` field**.
* Feature lookup: `SELECT … FROM <table> WHERE CAST(<feature_key> AS TEXT) = :key`.
* `verification_status` (`unverified | verified_by_user | disputed | superseded`) must be shown as **the author's claim**.
* Layers also list layer-level document uids in `layers[].documents`.

## 8. CRS handling (actual)

* All vectors in EPSG:4326 (lon/lat, x = lon); tiles EPSG:3857. The Viewer needs **no projection library to display data**.
* `layers[].source_crs` and `crs.source_project` (e.g. `EPSG:32650`, UTM 50N) are informational. A coordinate readout in the source CRS (UTM/TM-3) would need a projection library (e.g. proj4dart) — optional feature.
* Measurements must be geodesic on WGS84 (data are geographic).

## 9. Versioning (actual)

`format_version` SemVer; reader supports major 0; minor > reader minor → load and warn. `style_version` separate (0.1.0). MBTiles metadata carries `wanomaps_tileset_uid`, `wanomaps_config_hash`, `wanomaps_sparse`.

## 10. Known compatibility risks (found in the real package)

| # | Risk | Evidence | Impact | Mitigation |
|---|---|---|---|---|
| C1 | **Very large geometries** | One `SK_Kawasan_397` polygon = 1.3 MB WKB (~80 k vertices); GeoPackage 53 MB uncompressed | Drawing raw geometry on a phone is slow/memory-heavy | Render from **vector tiles**, query attributes from GeoPackage (see §11, decision V1) |
| C2 | Invisible point layers | `Anotasi_Label_*`: transparent 0.38 px markers whose rule-based labels were not exported | Layer looks empty on mobile | Builder fix: support simple rule-based labels; Viewer shows "no visible symbol" hint |
| C3 | No basemap in packages | `basemaps[]` always empty in 0.1 | Viewer must provide its own (licensed) basemaps | Viewer basemap catalogue (OSM per policy, MapLibre demo tiles, user tile URLs) |
| C4 | Empty-geometry encoding | GDAL writes empty geometries | Naïve parser crashes or draws at 0,0 | Honour flags bit 4 |
| C5 | Sparse MBTiles | `skip_empty` default on | Missing tile ≠ error | Treat 404 tiles as transparent |
| C6 | Feature-key links per single feature only | Owner's data: one plantation block = many polygons | Can't attach a block plan to a whole block | Builder roadmap: "link by attribute value" |

## 11. Implementation requirements for Flutter

1. **Archive**: Dart `archive` package (pure Dart) for ZIP reading; validate `mimetype`, manifest, safe paths, sizes; SHA-256 check (`crypto`) on import in a background isolate.
2. **Storage**: extract `vectors.gpkg`, `*.mbtiles`, thumbnail to `<app docs>/projects/<project_uid>/`; keep the original `.wmp` untouched; a project library DB (SQLite) for metadata.
3. **GeoPackage reader**: `sqflite`/`sqlite3` read-only; implement GPKG header + WKB parser (Point, LineString, Polygon, Multi*, Z ignored, empty flag); bbox queries through the R-tree tables.
4. **Rendering — decision V1 (recommended)**: MapLibre (GPU) via the maintained Flutter plugin.
   * Small layers: GeoJSON sources generated from the GeoPackage.
   * Large layers (C1): **WMP 0.2 additive proposal** — Builder also writes per-layer **MVT vector tiles** (`data/tiles/<uid>.mbtiles`, `tile_type: "vector"`), generated with GDAL's MVT driver (available in the Builder environment). The Viewer renders tiles and uses the GeoPackage only for identify/search/attributes. This keeps 80 k-vertex polygons smooth at every zoom.
   * Until WMP 0.2 exists: simplify geometries per zoom on import (Douglas–Peucker in an isolate) and cache the result.
5. **Style translation**: WMP styles → MapLibre style layers (`fill`, `line`, `circle`/`symbol`), categorized → `match`, graduated → `step`, rule filters → MapLibre expressions; colours `#RRGGBBAA` → `rgba()`; dash arrays scaled by line width. Unsupported pieces go into the import report.
6. **Raster tiles**: MapLibre raster source from a local MBTiles (serve via a tiny in-app tile provider or plugin support); remember TMS row flip.
7. **Popup**: §6 rules + documents via §7 lookup; PDFs opened with an in-app PDF viewer.
8. **Import report**: every layer/document/tileset → loaded / skipped (why) / error; never silent.
9. **Fixtures**: generate small synthetic packages with the Builder's own export engine (all geometry types, categorized/graduated/rule-based styles, documents with feature links, a raster tileset, a corrupt package); keep the owner's real package **out of git** and test it locally.
