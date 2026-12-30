# Pre-build size indication and map labels

The estimate is a heuristic planning range, never a statistical confidence
interval or promise that the map fits. It updates locally without a download.
It uses selected area, detail, relative category costs and comparable nearby
history. Actual compiled size replaces the estimate for an unchanged recipe.
Maps made with an older style cannot supply a falsely exact current result.

Style 2 explicitly assigns OSM name/ref values to Garmin labels for roads,
POIs and polygons. Style 1 omitted general labels; those maps must be rebuilt
and resent to show street names. Existing history files are not changed.

Calibration: public OSM region of 12.084146490947115 km², current default
category sets, the same mkgmap compiler and style 2. File sizes in bytes:

| Profile | Overview | Standard | Fine |
| --- | ---: | ---: | ---: |
| Land | 51,200 | 72,704 | 455,680 |
| Water | 35,328 | 41,984 | 69,632 |

Relative category weights approximate how much geometry each class commonly
adds. They are not per-category measured byte costs. The generic range is
deliberately broad because density varies around the world. A comparable
recent map within 30 km can refine density, but still does not make the range
a bound. New maps with another style revision ignore old history calibration.

Validation includes area/detail/category changes, a held-out Tokyo build,
history-based estimation and invalidating stale exact sizes. A compiler
integration test checks named road, cafe and lake strings in the actual LBL
output. App self-test sends drag events through the window for both rectangle
and circle, checks a completed area and verifies the map center stays fixed.
