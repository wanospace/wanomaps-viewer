"""Generate WMP test fixtures with the real WanoMaps Builder export engine.

Run with the QGIS Python (needs the Builder checkout next to this repo):

    python-qgis-ltr.bat tool/make_fixtures.py [path/to/wanomaps-builder]

Writes test/fixtures/*.wmp plus test/fixtures/expected.json — the ground truth the Dart reader
tests compare against (computed with the Builder's own stdlib reference reader, not by hand).
All data are synthetic.
"""

from __future__ import annotations

import json
import os
import shutil
import sqlite3
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
VIEWER = os.path.dirname(HERE)
BUILDER = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(VIEWER), "wanomaps-builder")
OUT = os.path.join(VIEWER, "test", "fixtures")
os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
sys.path[:0] = [BUILDER, os.path.join(BUILDER, "tests"), os.path.join(BUILDER, "scripts")]

from utilities import qgis_app  # noqa: E402  (Builder test helper)

qgis_app()

from make_sample_data import _write_minimal_pdf, make_samples  # noqa: E402
from qgis.core import (  # noqa: E402
    QgsCategorizedSymbolRenderer, QgsFeature, QgsGeometry, QgsGraduatedSymbolRenderer, QgsPointXY,
    QgsProject, QgsRasterLayer, QgsRendererCategory, QgsRendererRange, QgsRuleBasedRenderer, QgsSymbol,
    QgsVectorLayer,
)
from qgis.PyQt.QtGui import QColor  # noqa: E402

from wanomaps_builder.core.document_manager import DocumentManager  # noqa: E402
from wanomaps_builder.core.export_engine import ExportEngine  # noqa: E402
from wanomaps_builder.core.layer_config_manager import LayerConfigManager  # noqa: E402
from wanomaps_builder.core.layer_manager import LayerManager  # noqa: E402
from wanomaps_builder.core.offline_manager import OfflineManager  # noqa: E402
from wanomaps_builder.core.project_manager import ProjectManager  # noqa: E402
from wanomaps_builder.core.style_manager import LabelStyle, apply_label_style  # noqa: E402
from wanomaps_builder.formats.wmp_reader import WmpPackage, validate_package  # noqa: E402


def symbol(layer, color):
    s = QgsSymbol.defaultSymbol(layer.geometryType())
    s.setColor(QColor(color))
    return s


def memory_layer(uri, name, rows):
    layer = QgsVectorLayer(uri, name, "memory")
    feats = []
    for attrs, wkt in rows:
        f = QgsFeature(layer.fields())
        f.setAttributes(attrs)
        if wkt:
            f.setGeometry(QgsGeometry.fromWkt(wkt))
        feats.append(f)
    ok, _ = layer.dataProvider().addFeatures(feats)
    assert ok, layer.dataProvider().lastError()
    return layer


class Env:
    def __init__(self, folder, name):
        self.project = QgsProject()
        self.pm = ProjectManager(self.project)
        self.lm = LayerManager(self.project)
        self.cm = LayerConfigManager(self.project)
        self.dm = DocumentManager(self.project, self.lm, self.cm)
        self.om = OfflineManager(self.project, self.lm)
        self.engine = ExportEngine(self.pm, self.lm, self.cm, self.dm, self.om)
        self.pm.enable(name, "WanoMaps fixtures", "Synthetic test project")
        self.pm.save(os.path.join(folder, name.replace(" ", "_") + ".qgz"))

    def export(self, path):
        report = self.engine.export(path)
        assert report.success, report.to_text()
        check = validate_package(path)
        assert check.ok, check.to_text()
        return report

    def close(self):
        for m in (self.om, self.dm, self.lm, self.pm):
            m.disconnect_signals()
        self.project.clear()


def build_vectors(work):
    env = Env(work, "Fixture Vectors")
    p = env.project
    permits = memory_layer(
        "Polygon?crs=EPSG:32749&field=permit_no:string(20)&field=company:string(80)&field=type:string(20)"
        "&field=area_ha:double&field=issued:date&field=internal:integer", "Mining permits",
        [(["IUP-0001", "PT Satu", "OP", 120.5, None, 7], "POLYGON((430000 9160000,431000 9160000,431000 9161000,430000 9161000,430000 9160000))"),
         (["IUP-0002", "PT Dua", "EKS", 80.25, None, 8], "POLYGON((432000 9160000,433000 9160000,432500 9161000,432000 9160000))"),
         (["IUP-0003", "PT Tiga", "OP", 300.0, None, 9], "MULTIPOLYGON(((434000 9160000,435000 9160000,435000 9161000,434000 9160000)),((435500 9160000,436000 9160000,436000 9160500,435500 9160000)))")])
    sym = QgsSymbol.defaultSymbol(permits.geometryType())
    permits.setRenderer(QgsCategorizedSymbolRenderer("type", [
        QgsRendererCategory("OP", symbol(permits, "#2E7D32"), "Operasi Produksi"),
        QgsRendererCategory("EKS", symbol(permits, "#F9A825"), "Eksplorasi"),
        QgsRendererCategory("", sym.clone(), "Lainnya")]))
    apply_label_style(permits, LabelStyle(field="permit_no", font_size=10, color="#212121", buffer=True))

    roads = memory_layer("LineString?crs=EPSG:4326&field=name:string(40)&field=lanes:integer", "Roads",
                         [(["Jalan Utama", 2], "LINESTRING(110.36 -7.80,110.40 -7.78,110.45 -7.79)"),
                          (["Jalan Kebun", 1], "LINESTRING(110.37 -7.81,110.38 -7.82)")])
    ranges = [QgsRendererRange(0, 1, symbol(roads, "#9E9E9E"), "1 lajur"), QgsRendererRange(1, 4, symbol(roads, "#E53935"), "2+ lajur")]
    roads.setRenderer(QgsGraduatedSymbolRenderer("lanes", ranges))

    wells = memory_layer("Point?crs=EPSG:4326&field=well_id:string(10)&field=depth_m:double&field=status:string(10)", "Wells",
                         [(["W-1", 30.0, "aktif"], "POINT(110.41 -7.79)"), (["W-2", 45.5, "mati"], "POINT(110.42 -7.795)"),
                          (["W-3", 12.25, "aktif"], "POINT(110.43 -7.80)"), (["W-4", None, None], None)])
    root = QgsRuleBasedRenderer.Rule(None)
    for expr, color, label in (("\"status\" = 'aktif'", "#1E88E5", "Aktif"), ("ELSE", "#757575", "Lainnya")):
        root.appendChild(QgsRuleBasedRenderer.Rule(symbol(wells, color), 0, 0, expr, label))
    wells.setRenderer(QgsRuleBasedRenderer(root))

    codes = QgsVectorLayer("None?field=code:string(5)&field=label:string(30)", "Codes", "memory")
    for code, label in (("OP", "Operasi Produksi"), ("EKS", "Eksplorasi")):
        f = QgsFeature(codes.fields())
        f.setAttributes([code, label])
        codes.dataProvider().addFeatures([f])

    group = p.layerTreeRoot().insertGroup(0, "Infrastruktur")
    for lyr in (codes, permits):
        p.addMapLayer(lyr)
    for lyr in (roads, wells):
        p.addMapLayer(lyr, False)
        group.addLayer(lyr)
    env.lm.ensure_uids()

    cfg = env.cm.get(permits)
    cfg.feature_key = "permit_no"
    cfg.display_name = "Izin Tambang"
    cfg.field("permit_no").role = "title"
    cfg.field("permit_no").alias = "Nomor izin"
    cfg.field("company").role = "subtitle"
    cfg.field("internal").visible = False
    cfg.legend_label = "IUP"
    env.cm.save(permits, cfg)
    env.cm.set_legend_title("Peta Fixture")

    pdf = os.path.join(work, "SK_001.pdf")
    _write_minimal_pdf(pdf, "SK 001")
    doc = env.dm.add_file(pdf, title="SK 001/2024", category="government_decree", document_number="001/2024",
                          verification_status="verified_by_user")
    env.dm.link_features(doc.uid, permits, [1, 3])
    env.dm.link_layer(doc.uid, LayerManager.uid_of(permits))
    env.dm.link_project(doc.uid)
    path = os.path.join(OUT, "vectors.wmp")
    env.export(path)
    env.close()
    return path


def build_raster(work, samples):
    env = Env(work, "Fixture Raster")
    dem = QgsRasterLayer(samples["dem_utm49s.tif"], "DEM")
    env.project.addMapLayer(dem)
    cfg = env.om.suggest([dem])
    cfg.name, cfg.min_zoom, cfg.max_zoom = "DEM tiles", 12, 14
    env.om.save(cfg)
    path = os.path.join(OUT, "raster.wmp")
    env.export(path)
    env.close()
    return path


def expected_for(path):
    """Ground truth extracted with the Builder's stdlib reader."""
    with WmpPackage(path) as pkg:
        m = pkg.manifest
        styles = json.loads(pkg.read("styles/styles.json"))
        out = {"project_name": m["project"]["name"], "format_version": m["format_version"],
               "layers": [], "documents": len(m["documents"]), "tilesets": len(m["tilesets"]),
               "renderers": {l["name"]: styles["styles"][l["style"]]["renderer"] for l in m["layers"] if l.get("style")},
               "labels": sorted(styles["labels"]), "legend_title": m["legend"]["title"]}
        tmp = tempfile.mkdtemp()
        gpkg = pkg.extract_to("data/vectors.gpkg", tmp) if "data/vectors.gpkg" in pkg.names() else None
        for layer in m["layers"]:
            entry = {"uid": layer["uid"], "name": layer["name"], "kind": layer["kind"],
                     "geometry_type": layer.get("geometry_type"), "feature_count": layer.get("feature_count"),
                     "visible": layer["visible"]}
            if gpkg and layer["kind"] in ("vector", "table"):
                con = sqlite3.connect(gpkg)
                cols = [c[1] for c in con.execute(f'PRAGMA table_info("{layer["source"]["table"]}")')]
                row = con.execute(f'SELECT * FROM "{layer["source"]["table"]}" ORDER BY wmp_fid LIMIT 1').fetchone()
                entry["first_row"] = {c: v for c, v in zip(cols, row) if c != "geom"}
                con.close()
            out["layers"].append(entry)
        shutil.rmtree(tmp, ignore_errors=True)
        return out


def main():
    os.makedirs(OUT, exist_ok=True)
    work = tempfile.mkdtemp(prefix="wmp_fixtures_")
    samples = make_samples(os.path.join(work, "samples"))
    expected = {}
    for name, path in (("vectors.wmp", build_vectors(work)), ("raster.wmp", build_raster(work, samples))):
        expected[name] = expected_for(path)
        print(f"{name}: {os.path.getsize(path):,} bytes, {len(expected[name]['layers'])} layers")
    # corrupt fixture: truncated copy of vectors.wmp
    data = open(os.path.join(OUT, "vectors.wmp"), "rb").read()
    with open(os.path.join(OUT, "corrupt_truncated.wmp"), "wb") as fh:
        fh.write(data[: len(data) // 2])
    expected["corrupt_truncated.wmp"] = {"valid": False}
    with open(os.path.join(OUT, "expected.json"), "w", encoding="utf-8") as fh:
        json.dump(expected, fh, ensure_ascii=False, indent=1, default=str)
    shutil.rmtree(work, ignore_errors=True)
    print("fixtures written to", OUT)


if __name__ == "__main__":
    main()
