#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 0df94ff7097961e92fd7812036a24b145bc13ca8
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .[test] --verbose
git checkout 0df94ff7097961e92fd7812036a24b145bc13ca8 astropy/wcs/wcsapi/wrappers/tests/test_sliced_wcs_coupled.py
git apply -v - <<'EOF_114329324912'
diff --git a/astropy/wcs/wcsapi/wrappers/tests/test_sliced_wcs_coupled.py b/astropy/wcs/wcsapi/wrappers/tests/test_sliced_wcs_coupled.py
new file mode 100644
index 000000000..6a8b2f404
--- /dev/null
+++ b/astropy/wcs/wcsapi/wrappers/tests/test_sliced_wcs_coupled.py
@@ -0,0 +1,206 @@
+import numpy as np
+
+from astropy.wcs import WCS
+from astropy.wcs.wcsapi import SlicedLowLevelWCS, HighLevelWCSWrapper
+from astropy.wcs.utils import wcs_to_celestial_frame
+from astropy.coordinates import SkyCoord
+import astropy.units as u
+
+
+COUPLED_WCS_HEADER = {
+    'WCSAXES': 3,
+    'CRPIX1': (100 + 1)/2,
+    'CRPIX2': (25 + 1)/2,
+    'CRPIX3': 1.0,
+    'PC1_1': 0.0,
+    'PC1_2': -1.0,
+    'PC1_3': 0.0,
+    'PC2_1': 1.0,
+    'PC2_2': 0.0,
+    'PC2_3': -1.0,
+    'CDELT1': 5,
+    'CDELT2': 5,
+    'CDELT3': 0.055,
+    'CUNIT1': 'arcsec',
+    'CUNIT2': 'arcsec',
+    'CUNIT3': 'Angstrom',
+    'CTYPE1': 'HPLN-TAN',
+    'CTYPE2': 'HPLT-TAN',
+    'CTYPE3': 'WAVE',
+    'CRVAL1': 0.0,
+    'CRVAL2': 0.0,
+    'CRVAL3': 1.05,
+}
+
+# RA/DEC version to enable HighLevelWCSWrapper + SkyCoord tests using a celestial frame recognized by Astropy.
+RADEC_COUPLED_WCS_HEADER = {
+    'WCSAXES': 3,
+    'CRPIX1': (100 + 1)/2,
+    'CRPIX2': (25 + 1)/2,
+    'CRPIX3': 1.0,
+    'PC1_1': 0.0,
+    'PC1_2': -1.0,
+    'PC1_3': 0.0,
+    'PC2_1': 1.0,
+    'PC2_2': 0.0,
+    'PC2_3': -1.0,
+    # 5 arcsec expressed in degrees to match typical RA/DEC units
+    'CDELT1': 5/3600.0,
+    'CDELT2': 5/3600.0,
+    'CDELT3': 0.055,
+    'CUNIT1': 'deg',
+    'CUNIT2': 'deg',
+    'CUNIT3': 'Angstrom',
+    'CTYPE1': 'RA---TAN',
+    'CTYPE2': 'DEC--TAN',
+    'CTYPE3': 'WAVE',
+    'CRVAL1': 0.0,
+    'CRVAL2': 0.0,
+    'CRVAL3': 1.05,
+}
+
+
+def test_coupled_world_slicing_basic_index0():
+    # Original scenario: world coords derived from unsliced pixel (0,0,0) should map back to (0,0) in sliced WCS index 0
+    fits_wcs = WCS(header=COUPLED_WCS_HEADER)
+    sl0 = SlicedLowLevelWCS(fits_wcs, 0)
+    world = fits_wcs.pixel_to_world_values(0, 0, 0)
+    out_pix = sl0.world_to_pixel_values(world[0], world[1])
+
+    assert np.allclose(out_pix[0], 0)
+    assert np.allclose(out_pix[1], 0)
+
+
+def test_coupled_world_slicing_basic_index1():
+    # Same as above but for slice index 1 (second spectral pixel)
+    fits_wcs = WCS(header=COUPLED_WCS_HEADER)
+    sl1 = SlicedLowLevelWCS(fits_wcs, 1)
+    world = fits_wcs.pixel_to_world_values(0, 0, 1)
+    out_pix = sl1.world_to_pixel_values(world[0], world[1])
+
+    assert np.allclose(out_pix[0], 0)
+    assert np.allclose(out_pix[1], 0)
+
+
+def test_coupled_world_slicing_center_pixel_index0():
+    # World from a known "central" spatial pixel should round-trip via sliced WCS at index 0
+    fits_wcs = WCS(header=COUPLED_WCS_HEADER)
+    sl0 = SlicedLowLevelWCS(fits_wcs, 0)
+    px, py, pz = 49.5, 12.0, 0  # central spatial pixel and first spectral pixel
+    world = fits_wcs.pixel_to_world_values(px, py, pz)
+    out_pix = sl0.world_to_pixel_values(world[0], world[1])
+
+    assert np.allclose(out_pix[0], px)
+    assert np.allclose(out_pix[1], py)
+
+
+def test_coupled_world_slicing_center_pixel_index1():
+    # Same as center pixel test but for slice index 1
+    fits_wcs = WCS(header=COUPLED_WCS_HEADER)
+    sl1 = SlicedLowLevelWCS(fits_wcs, 1)
+    px, py, pz = 49.5, 12.0, 1
+    world = fits_wcs.pixel_to_world_values(px, py, pz)
+    out_pix = sl1.world_to_pixel_values(world[0], world[1])
+
+    assert np.allclose(out_pix[0], px)
+    assert np.allclose(out_pix[1], py)
+
+
+def test_coupled_world_slicing_broadcast_multiple_points():
+    # Test broadcasting with multiple world points for sliced WCS
+    fits_wcs = WCS(header=COUPLED_WCS_HEADER)
+    sl0 = SlicedLowLevelWCS(fits_wcs, 0)
+
+    # Two points: (0,0,0) and (49.5,12,0)
+    w0 = fits_wcs.pixel_to_world_values(0, 0, 0)
+    w1 = fits_wcs.pixel_to_world_values(49.5, 12.0, 0)
+
+    # Stack as arrays
+    world_x = np.array([w0[0], w1[0]])
+    world_y = np.array([w0[1], w1[1]])
+
+    out_pix = sl0.world_to_pixel_values(world_x, world_y)
+
+    assert np.allclose(out_pix[0], np.array([0.0, 49.5]))
+    assert np.allclose(out_pix[1], np.array([0.0, 12.0]))
+
+
+def test_high_level_wrapper_world_to_pixel_finite_and_correct_index0():
+    # High-level test using RA/DEC TAN projection to ensure celestial frame recognition
+    fits_wcs = WCS(header=RADEC_COUPLED_WCS_HEADER)
+    ll_sliced_wcs = SlicedLowLevelWCS(fits_wcs, 0)
+    hl_sliced_wcs = HighLevelWCSWrapper(ll_sliced_wcs)
+
+    frame = wcs_to_celestial_frame(fits_wcs)
+    pt = SkyCoord(ra=0 * u.deg, dec=0 * u.deg, frame=frame)
+
+    # Reference unsliced conversion using low-level values to avoid SpectralCoord warnings.
+    # Anchor spectral to the world value for the fixed (removed) axis at slice index 0.
+    spectral_anchor = fits_wcs.pixel_to_world_values(0, 0, 0)[2]
+    px, py, _ = fits_wcs.world_to_pixel_values(pt.ra.deg, pt.dec.deg, spectral_anchor)
+
+    out_pix = hl_sliced_wcs.world_to_pixel(pt)
+    assert np.all(np.isfinite(out_pix[0]))
+    assert np.all(np.isfinite(out_pix[1]))
+    assert np.allclose(out_pix[0], px, rtol=0, atol=1e-6)
+    assert np.allclose(out_pix[1], py, rtol=0, atol=1e-6)
+
+
+def test_high_level_wrapper_world_to_pixel_finite_and_correct_index1():
+    # Same HL test for slice index 1 using RA/DEC
+    fits_wcs = WCS(header=RADEC_COUPLED_WCS_HEADER)
+    ll_sliced_wcs = SlicedLowLevelWCS(fits_wcs, 1)
+    hl_sliced_wcs = HighLevelWCSWrapper(ll_sliced_wcs)
+
+    frame = wcs_to_celestial_frame(fits_wcs)
+    pt = SkyCoord(ra=0 * u.deg, dec=0 * u.deg, frame=frame)
+
+    # Reference unsliced conversion using low-level values to avoid SpectralCoord warnings.
+    # Anchor spectral to the world value for the fixed (removed) axis at slice index 1.
+    spectral_anchor = fits_wcs.pixel_to_world_values(0, 0, 1)[2]
+    px, py, _ = fits_wcs.world_to_pixel_values(pt.ra.deg, pt.dec.deg, spectral_anchor)
+    out_pix = hl_sliced_wcs.world_to_pixel(pt)
+
+    assert np.all(np.isfinite(out_pix[0]))
+    assert np.all(np.isfinite(out_pix[1]))
+    assert np.allclose(out_pix[0], px, rtol=0, atol=1e-6)
+    assert np.allclose(out_pix[1], py, rtol=0, atol=1e-6)
+
+
+def test_multiple_dropped_world_axes_distinct_defaults_monkeypatch(monkeypatch):
+    # 4D WCS: RA, DEC, WAVE, TIME; keep spatial pixel axes (x, y), drop WAVE and TIME.
+    header = {
+        'WCSAXES': 4,
+        'CRPIX1': (100 + 1)/2,
+        'CRPIX2': (25 + 1)/2,
+        'CRPIX3': 1.0,
+        'CRPIX4': 1.0,
+        'PC1_1': 1.0, 'PC1_2': 0.0, 'PC1_3': 0.0, 'PC1_4': 0.0,
+        'PC2_1': 0.0, 'PC2_2': 1.0, 'PC2_3': 0.0, 'PC2_4': 0.0,
+        'PC3_1': 0.0, 'PC3_2': 0.0, 'PC3_3': 1.0, 'PC3_4': 0.0,
+        'PC4_1': 0.0, 'PC4_2': 0.0, 'PC4_3': 0.0, 'PC4_4': 1.0,
+        'CDELT1': 5/3600.0, 'CDELT2': 5/3600.0, 'CDELT3': 0.055, 'CDELT4': 2.0,
+        'CUNIT1': 'deg', 'CUNIT2': 'deg', 'CUNIT3': 'Angstrom', 'CUNIT4': 's',
+        'CTYPE1': 'RA---TAN', 'CTYPE2': 'DEC--TAN', 'CTYPE3': 'WAVE', 'CTYPE4': 'TIME',
+        'CRVAL1': 0.0, 'CRVAL2': 0.0, 'CRVAL3': 1.05, 'CRVAL4': 42.0,
+    }
+    w = WCS(header=header)
+    sl = SlicedLowLevelWCS(w, (int((100 + 1)/2 - 1), int((25 + 1)/2 - 1), slice(None), slice(None)))
+
+    # RA/DEC world values at representative pixel
+    wx, wy, wz, wt = w.pixel_to_world_values(49.5, 12.0, 0, 0)
+
+    # Capture the world args passed to the underlying WCS
+    captured = {}
+    orig = w.world_to_pixel_values
+    def wrapper(*args, **kwargs):
+        captured['args'] = args
+        return orig(*args, **kwargs)
+    monkeypatch.setattr(w, 'world_to_pixel_values', wrapper)
+
+    # Provide only kept world axes (RA, DEC)
+    sl.world_to_pixel_values(wx, wy)
+
+    # Verify two dropped axes received distinct defaults (mutant reuses one)
+    assert 'args' in captured and len(captured['args']) == 4
+    assert captured['args'][2] != captured['args'][3]

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA astropy/wcs/wcsapi/wrappers/tests/test_sliced_wcs_coupled.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 0df94ff7097961e92fd7812036a24b145bc13ca8 astropy/wcs/wcsapi/wrappers/tests/test_sliced_wcs_coupled.py
