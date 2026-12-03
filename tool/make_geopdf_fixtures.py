"""Create GeoPDF test fixtures with QGIS/GDAL (run with QGIS Python):

    python-qgis-ltr.bat tool/make_geopdf_fixtures.py

Writes test/fixtures/pdf/{geo_gdal.pdf, geo_layout.pdf, plain.pdf, expected.json}.
expected.json holds each georeferenced PDF's corner coordinates as read back by GDAL.
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "test", "fixtures", "pdf")
BUILDER = os.path.abspath(os.path.join(HERE, "..", "..", "wanomaps-builder"))
sys.path[:0] = [BUILDER, os.path.join(BUILDER, "tests")]
os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

from utilities import qgis_app  # noqa: E402

qgis_app()

from osgeo import gdal, osr  # noqa: E402
from qgis.core import (  # noqa: E402
    QgsCoordinateReferenceSystem, QgsFeature, QgsGeometry, QgsLayoutExporter, QgsLayoutItemMap, QgsLayoutPoint,
    QgsLayoutSize, QgsPointXY, QgsPrintLayout, QgsProject, QgsRectangle, QgsUnitTypes, QgsVectorLayer,
)
from qgis.PyQt.QtGui import QColor  # noqa: E402

gdal.UseExceptions()
os.makedirs(OUT, exist_ok=True)
expected = {}


def corners_of(path):
    ds = gdal.Open(path)
    gt = ds.GetGeoTransform()
    srs = osr.SpatialReference(wkt=ds.GetProjection())
    wgs = osr.SpatialReference()
    wgs.ImportFromEPSG(4326)
    wgs.SetAxisMappingStrategy(osr.OAMS_TRADITIONAL_GIS_ORDER)
    srs.SetAxisMappingStrategy(osr.OAMS_TRADITIONAL_GIS_ORDER)
    ct = osr.CoordinateTransformation(srs, wgs)
    w, h = ds.RasterXSize, ds.RasterYSize
    pts = [(0, 0), (w, 0), (w, h), (0, h)]  # TL TR BR BL
    out = []
    for px, py in pts:
        x = gt[0] + px * gt[1] + py * gt[2]
        y = gt[3] + px * gt[4] + py * gt[5]
        lon, lat, _ = ct.TransformPoint(x, y)
        out.append([round(lon, 7), round(lat, 7)])
    return out


# 1) GDAL raster → ISO 32000 GeoPDF (UTM 50N, like the real project area)
mem = gdal.GetDriverByName("MEM").Create("", 200, 120, 3, gdal.GDT_Byte)
mem.SetGeoTransform([480000, 25, 0, 90000, 0, -25])
srs = osr.SpatialReference()
srs.ImportFromEPSG(32650)
mem.SetProjection(srs.ExportToWkt())
for b in range(1, 4):
    mem.GetRasterBand(b).Fill(60 * b)
path = os.path.join(OUT, "geo_gdal.pdf")
gdal.GetDriverByName("PDF").CreateCopy(path, mem, options=["GEO_ENCODING=ISO32000", "DPI=72"])
expected["geo_gdal.pdf"] = corners_of(path)

# 2) QGIS print layout with a map item, georeferenced (what a user exports from QGIS)
project = QgsProject.instance()
project.setCrs(QgsCoordinateReferenceSystem("EPSG:32650"))
layer = QgsVectorLayer("Polygon?crs=EPSG:32650", "blocks", "memory")
f = QgsFeature()
f.setGeometry(QgsGeometry.fromPolygonXY([[QgsPointXY(481000, 87000), QgsPointXY(484000, 87000),
                                          QgsPointXY(484000, 89000), QgsPointXY(481000, 89000)]]))
layer.dataProvider().addFeatures([f])
layer.renderer().symbol().setColor(QColor("#2E7D32"))
project.addMapLayer(layer)
layout = QgsPrintLayout(project)
layout.initializeDefaults()
item = QgsLayoutItemMap(layout)
item.attemptMove(QgsLayoutPoint(20, 20, QgsUnitTypes.LayoutMillimeters))
item.attemptResize(QgsLayoutSize(200, 150, QgsUnitTypes.LayoutMillimeters))
item.setCrs(QgsCoordinateReferenceSystem("EPSG:32650"))
item.setExtent(QgsRectangle(480000, 86250, 485000, 90000))  # same 4:3 aspect as the frame
item.setLayers([layer])
layout.addLayoutItem(item)
settings = QgsLayoutExporter.PdfExportSettings()
settings.appendGeoreference = True
settings.writeGeoPdf = False
path = os.path.join(OUT, "geo_layout.pdf")
res = QgsLayoutExporter(layout).exportToPdf(path, settings)
assert res == QgsLayoutExporter.Success, res
ext = item.extent()  # may be adjusted to the item aspect ratio
wgs = QgsCoordinateReferenceSystem("EPSG:4326")
from qgis.core import QgsCoordinateTransform  # noqa: E402
ct = QgsCoordinateTransform(item.crs(), wgs, project)
pts = [(ext.xMinimum(), ext.yMaximum()), (ext.xMaximum(), ext.yMaximum()), (ext.xMaximum(), ext.yMinimum()),
       (ext.xMinimum(), ext.yMinimum())]
expected["geo_layout.pdf"] = [[round(p.x(), 7), round(p.y(), 7)] for p in (ct.transform(QgsPointXY(*q)) for q in pts)]

# 3) plain PDF without georeference
settings.appendGeoreference = False
path = os.path.join(OUT, "plain.pdf")
assert QgsLayoutExporter(layout).exportToPdf(path, settings) == QgsLayoutExporter.Success

with open(os.path.join(OUT, "expected.json"), "w") as fh:
    json.dump(expected, fh, indent=1)
print(json.dumps(expected, indent=1))
