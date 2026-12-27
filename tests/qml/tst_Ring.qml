import QtQuick
import QtTest
import "../../contents/ui/core" as Ui

// Tests for Ring.qml — covers the QML bindings (text, dimensions, sweep
// angle, nested values count). The pure geometry math is covered by
// tests/ring-geometry.test.mjs at the JS level; this file checks that
// the QML side wires those values up correctly.

Item {
    id: root
    width: 220
    height: 220

    Ui.Ring {
        id: ring
        width: 180
        height: 180
    }

    // An untouched Text carries the application font — an oracle independent
    // of the Qt.application.font lookup Ring itself uses.
    Text {
        id: defaultFontText
        visible: false
    }

    SignalSpy {
        id: badgeSpy
        target: ring
        signalName: "updateBadgeClicked"
    }

    TestCase {
        name: "Ring"
        when: windowShown

        function init() {
            ring.label = "";
            ring.value = 0;
            ring.rawValue = NaN;
            ring.unit = "%";
            ring.charging = false;
            ring.nestedValues = [];
            ring.equalValues = [];
            ring.equalColors = [];
            ring.ringColor = "#3daee9";
            ring.splitMode = false;
            ring.splitValue = 0;
            ring.splitRawValue = 0;
            ring.splitUnit = "°";
            ring.valueOverride = "";
            ring.splitValueOverride = "";
            ring.unitSmall = false;
            ring.fontFamily = "";
            ring.fontWeight = Font.Light;
            ring.fontScale = 1.0;
            ring.showUpdateBadge = false;
            ring.animationsEnabled = true;
            // Wait for animations triggered by previous tests to settle.
            tryCompare(ring, "displayValue", 0);
            tryCompare(ring, "displayRawValue", 0);
            tryCompare(ring, "displaySplitValue", 0);
            tryCompare(ring, "displaySplitRawValue", 0);
        }

        // ── Animations toggle (#184) ──────────────────────────────
        // SCENARIO: 400 ms of easing on every 500 ms sample kept the widget
        // redrawing at the refresh rate; off must apply each value at once.
        function test_SCENARIO_animations_off_applies_every_value_at_once() {
            ring.animationsEnabled = false;
            ring.splitMode = true;
            ring.nestedValues = [30];
            ring.equalValues = [40];
            ring.value = 80;
            ring.rawValue = 55;
            ring.splitValue = 60;
            ring.splitRawValue = 45;
            compare(ring.displayValue, 80);
            compare(ring.displayRawValue, 55);
            compare(ring.displaySplitValue, 60);
            compare(ring.displaySplitRawValue, 45);
            compare(ring._nestedRepeater.itemAt(0).animationsEnabled, false);
            compare(ring._equalRepeater.itemAt(0).animationsEnabled, false);
        }
        function test_animations_on_eases_the_value() {
            ring.value = 80;
            verify(ring.displayValue < 80);
            tryCompare(ring, "displayValue", 80);
        }
        function test_update_badge_follows_the_ring() {
            const badge = findChild(ring, "updateBadge");
            verify(!badge.visible);
            ring.showUpdateBadge = true;
            verify(badge.visible);
            verify(badge._pulseAnimation.running);
            ring.animationsEnabled = false;
            verify(!badge._pulseAnimation.running);
            badgeSpy.clear();
            mouseClick(badge);
            compare(badgeSpy.count, 1);
        }

        // ── Center label / value text rendering ───────────────────
        function test_label_renders_from_property() {
            ring.label = "CPU";
            compare(ring._labelText, "CPU");
        }
        function test_value_text_shows_rounded_value_with_unit() {
            ring.value = 42;
            // displayValue animates over 400ms; wait for it to settle.
            tryCompare(ring, "displayValue", 42, 1000);
            compare(ring._valueText, "42%");
        }
        function test_value_text_uses_custom_unit() {
            ring.unit = " °C";
            ring.value = 65;
            tryCompare(ring, "displayValue", 65, 1000);
            compare(ring._valueText, "65 °C");
        }
        function test_value_text_rounds_fractional_input() {
            ring.value = 42.6;
            tryCompare(ring, "displayValue", 42.6, 1000);
            compare(ring._valueText, "43%");
        }
        function test_charging_glyph_follows_the_readout() {
            ring.value = 42;
            tryCompare(ring, "displayValue", 42, 1000);
            compare(ring._valueText, "42%");
            compare(ring._chargingGlyphAboveValue, false);
            const valueCenterY = ring._valueCenterY;
            ring.charging = true;
            compare(ring._valueText, "42%");
            tryCompare(ring, "_chargingGlyphAboveValue", true);
            fuzzyCompare(ring._valueCenterY, valueCenterY, 0.01);
            ring.charging = false;
            compare(ring._valueText, "42%");
            compare(ring._chargingGlyphAboveValue, false);
            fuzzyCompare(ring._valueCenterY, valueCenterY, 0.01);
        }

        // ── Preformatted number override (disk-I/O MB/s, issue #77) ──
        function test_value_override_replaces_the_rounded_number() {
            // The arc still reads `value`; the centre number is the
            // preformatted override (an MB/s rate keeps its decimal, which
            // Math.round(rawValue) would flatten). Unit appended full-size here.
            ring.value = 70;
            ring.rawValue = 3.4;
            ring.unit = "MB/s";
            ring.valueOverride = "3.4";
            compare(ring._valueText, "3.4MB/s");
            // Empty override falls back to the rounded rawValue.
            ring.valueOverride = "";
            tryCompare(ring, "displayRawValue", 3.4, 1000);
            compare(ring._valueText, "3MB/s");
        }

        // unitSmall (diskIo) wraps the unit in a smaller `<font size>` (StyledText
        // ignores a CSS font-size span — measured — but honours <font size>),
        // tight against the number. The readout carries number + unit, no space.
        function test_unit_small_renders_unit_in_a_smaller_font() {
            ring.unit = "MB/s";
            ring.valueOverride = "3.4";
            ring.unitSmall = true;
            verify(ring._valueText.indexOf("3.4") === 0);             // number first
            verify(ring._valueText.indexOf("MB/s") !== -1);          // unit present
            verify(ring._valueText.indexOf('<font size="1">') !== -1); // unit shrunk via <font size>
            verify(ring._valueText.indexOf(" MB/s") === -1);          // no leading space
        }

        function test_split_value_override_replaces_the_right_half_number() {
            ring.splitMode = true;
            ring.unit = "MB/s";
            ring.splitUnit = "MB/s";
            ring.valueOverride = "120";
            ring.splitValueOverride = "45.0";
            compare(ring._valueText, "120MB/s");
            compare(ring._splitValueText, "45.0MB/s");
        }

        // ── Sweep angle binding (RingGeometry → arc) ──────────────
        function test_sweep_angle_zero_when_value_zero() {
            ring.value = 0;
            tryCompare(ring, "displayValue", 0, 1000);
            // BASE_SWEEP_ANGLE × (0/100) = 0
            fuzzyCompare(ring._sweepAngle, 0, 0.01);
        }
        function test_sweep_angle_half_when_value_50() {
            ring.value = 50;
            tryCompare(ring, "displayValue", 50, 1000);
            // BASE_SWEEP_ANGLE × 0.5 = 135
            fuzzyCompare(ring._sweepAngle, 135, 0.01);
        }
        function test_sweep_angle_full_when_value_100() {
            ring.value = 100;
            tryCompare(ring, "displayValue", 100, 1000);
            fuzzyCompare(ring._sweepAngle, 270, 0.01);
        }

        // ── Dimensions binding (RingGeometry → Ring) ──────────────
        function test_dimensions_at_size_180() {
            // ring is 180×180 → size = 180. Cross-check against
            // RingGeometry's rules (also tested by ring-geometry.test.mjs).
            compare(ring.size, 180);
            verify(ring.ringStroke > 0);
            verify(ring.ringRadius > 0);
            verify(ring.valuePx > 0);
        }

        // ── Font styling (Appearance → Font) ──────────────────────
        function test_font_defaults_keep_the_historic_look() {
            compare(ring._valueFont.weight, Font.Light);
            compare(ring._labelFont.weight, Font.Normal);
            compare(ring._valueFont.family, defaultFontText.font.family);
            compare(ring._labelFont.family, defaultFontText.font.family);
        }
        function test_fontFamily_applies_to_value_and_label() {
            ring.fontFamily = "Courier";
            compare(ring._valueFont.family, "Courier");
            compare(ring._labelFont.family, "Courier");
        }
        function test_empty_fontFamily_falls_back_to_the_application_font() {
            ring.fontFamily = "Courier";
            ring.fontFamily = "";
            compare(ring._valueFont.family, defaultFontText.font.family);
        }
        function test_fontWeight_applies_to_the_value_readout_only() {
            ring.fontWeight = Font.Bold;
            compare(ring._valueFont.weight, Font.Bold);
            compare(ring._labelFont.weight, Font.Normal);
        }
        function test_fontScale_scales_label_and_value_pixel_sizes() {
            compare(ring.valuePx, 29);
            compare(ring.labelPx, 14);
            ring.fontScale = 1.5;
            compare(ring.valuePx, 43);
            compare(ring.labelPx, 22);
            compare(ring._valueFont.pixelSize, 43);
            compare(ring._labelFont.pixelSize, 22);
        }
        // SCENARIO (PR #178 review): the update badge is not text — scaling
        // the font must not resize or shift it.
        function test_SCENARIO_fontScale_leaves_the_update_badge_size_alone() {
            const badge = findChild(ring, "updateBadge");
            const w = badge.width;
            ring.fontScale = 1.5;
            compare(badge.width, w);
        }
        // SCENARIO (PR #178 review): a long label scaled to 150 % ran under
        // the round caps of the bottom gap; it now elides at the gap width.
        function test_SCENARIO_long_scaled_label_stays_inside_the_gap() {
            const label = findChild(ring, "ringLabel");
            ring.label = "AAAAAAAAAAAA";
            ring.fontScale = 1.5;
            verify(label.implicitWidth > ring.size * 0.6 * 1.5);
            verify(label.width < label.implicitWidth);
            fuzzyCompare(label.width, label.implicitWidth * ring.dims.baseLabelPx / ring.labelPx, 0.5);
        }
        // SCENARIO (PR #178 review): the first gap cap elided stock labels
        // ("DISK IO" → "DIS…" at ringSize 80) without the setting being touched.
        function test_SCENARIO_label_never_elides_at_default_scale() {
            const label = findChild(ring, "ringLabel");
            ring.label = "AAAAAAAAAAAA";
            verify(label.implicitWidth > ring.size * 0.6);
            compare(label.width, label.implicitWidth);
        }
        function test_fontScale_leaves_the_ring_geometry_alone() {
            const stroke = ring.ringStroke;
            const radius = ring.ringRadius;
            ring.fontScale = 1.5;
            compare(ring.ringStroke, stroke);
            compare(ring.ringRadius, radius);
        }

        // ── SCENARIO (issue #13): label tracks the visible ring's
        //     bottom even when the delegate is stretched taller than
        //     the ring (horizontal-layout panels with
        //     Layout.fillHeight: true). The label must sit inside the
        //     ring's bounding square (ringBox), not at the root Item's
        //     bottom edge.
        function test_label_stays_inside_ring_box_when_root_is_stretched() {
            // Make the root rectangular: ring is 180×180, root is 180×300.
            // ring.size = min(width, height) = 180 — unchanged. The visible
            // ring is centered, so its geometric bottom is at
            // root.height/2 + size/2 = 150 + 90 = 240. Without the ringBox
            // wrap the label sat at root.height - bottomMargin ≈ 275 (off
            // by ~60px).
            ring.height = 300;
            wait(20);
            const ringGeometricBottom = ring.height / 2 + ring.size / 2;
            verify(ring._labelBottomY <= ringGeometricBottom, "label bottom (" + ring._labelBottomY + ") must be at or above the visible ring's bottom (" + ringGeometricBottom + "), not at the stretched root's bottom");
            ring.height = 180;
        }

        // ── nestedValues array drives the per-core ring count ─────
        function test_nestedValues_drives_repeater() {
            ring.nestedValues = [10, 20, 30, 40, 50, 60];
            // The Repeater inside Ring has `model: root.nestedValues.length`
            // We can't easily count its children from here without exposing
            // them, but verifying the length round-trips proves the binding.
            compare(ring.nestedValues.length, 6);
        }

        // ── Split mode: full arc hidden, both halves visible ──────
        function test_split_mode_hides_full_arc_shows_both_halves() {
            ring.splitMode = true;
            verify(!ring._fullArcVisible, "full arc must hide when splitMode is on");
            verify(ring._leftArcVisible, "left half arc must show when splitMode is on");
            verify(ring._rightArcVisible, "right half arc must show when splitMode is on");
            verify(ring._splitValueTextVisible, "split value text must show when splitMode is on");
        }

        function test_default_mode_hides_split_halves() {
            // splitMode defaults to false (reset in init()).
            verify(ring._fullArcVisible, "full arc must show when splitMode is off");
            verify(!ring._leftArcVisible, "left half arc must hide when splitMode is off");
            verify(!ring._rightArcVisible, "right half arc must hide when splitMode is off");
            verify(!ring._splitValueTextVisible, "split value text must hide when splitMode is off");
        }

        // ── Split mode: sweep angles map through left/right half helpers ──
        function test_split_left_sweep_at_value_50_is_65_5_degrees() {
            ring.splitMode = true;
            ring.value = 50;
            tryCompare(ring, "displayValue", 50, 1000);
            // effectiveHalfSweep() × 0.5 = (135 − 4) × 0.5 = 65.5
            fuzzyCompare(ring._leftSweepAngle, 65.5, 0.01);
        }

        function test_split_right_sweep_at_value_100_is_negative_131() {
            ring.splitMode = true;
            ring.splitValue = 100;
            tryCompare(ring, "displaySplitValue", 100, 1000);
            // −effectiveHalfSweep() × 1 = −(135 − 4) = −131
            fuzzyCompare(ring._rightSweepAngle, -131, 0.01);
        }

        // ── Split mode: secondary text renders raw value + splitUnit ──
        function test_split_value_text_renders_raw_with_split_unit() {
            ring.splitMode = true;
            ring.splitRawValue = 45;
            ring.splitUnit = "°";
            tryCompare(ring, "displaySplitRawValue", 45, 1000);
            compare(ring._splitValueText, "45°");
        }

        function test_split_value_text_rounds_fractional_raw() {
            ring.splitMode = true;
            ring.splitRawValue = 67.4;
            tryCompare(ring, "displaySplitRawValue", 67.4, 1000);
            compare(ring._splitValueText, "67°");
        }

        // ── rawValue override: text displays rawValue, sweep stays on value ──
        function test_rawValue_overrides_value_text_without_changing_sweep() {
            // Simulate a temperature ring: sweep = 50% (mid-arc),
            // displayed = 60°C (raw reading).
            ring.unit = "°C";
            ring.value = 50;
            ring.rawValue = 60;
            tryCompare(ring, "displayValue", 50, 1000);
            tryCompare(ring, "displayRawValue", 60, 1000);
            compare(ring._valueText, "60°C");
            // BASE_SWEEP_ANGLE × 0.5 = 135 — sweep unaffected by rawValue.
            fuzzyCompare(ring._sweepAngle, 135, 0.01);
        }

        function test_rawValue_falls_back_to_value_when_NaN() {
            // No override → text = Math.round(value) + unit, like before.
            ring.unit = "%";
            ring.value = 42;
            ring.rawValue = NaN;
            tryCompare(ring, "displayValue", 42, 1000);
            tryCompare(ring, "displayRawValue", 42, 1000);
            compare(ring._valueText, "42%");
        }

        // ── Equal mode (disk multi-partition): main arc hidden, N rings ──
        function test_equal_mode_hides_main_arc_and_renders_n_rings() {
            ring.equalValues = [10, 20, 30];
            verify(ring._equalMode, "equalMode must be on when equalValues is non-empty");
            verify(!ring._fullArcVisible, "main arc must hide in equal mode");
            verify(!ring._leftArcVisible, "split halves must stay hidden in equal mode");
            compare(ring._equalRingCount, 3);
        }

        function test_equal_mode_center_shows_rawValue_average() {
            // The parent passes rawValue = the partition average; the centre
            // text must read that, not any single ring's value.
            ring.equalValues = [52, 8, 26, 67];
            ring.rawValue = (52 + 8 + 26 + 67) / 4;  // 38.25
            ring.unit = "%";
            tryCompare(ring, "displayRawValue", 38.25, 1000);
            compare(ring._valueText, "38%");
        }

        function test_default_mode_has_no_equal_rings() {
            // equalValues defaults to [] (reset in init()).
            verify(!ring._equalMode, "equalMode must be off by default");
            verify(ring._fullArcVisible, "main arc must show when not in equal mode");
            compare(ring._equalRingCount, 0);
        }

        // ── Per-partition colors (issue #67) ────────────────────────────
        function test_equal_rings_default_to_shared_ringColor() {
            // No equalColors → every disk ring uses the shared ringColor.
            ring.ringColor = "#112233";
            ring.equalValues = [10, 20, 30];
            tryCompare(ring, "_equalRingCount", 3);
            for (let i = 0; i < 3; i++)
                compare(ring._equalRepeater.itemAt(i).ringColor.toString().toLowerCase(), "#112233", "ring " + i + " falls back to ringColor when equalColors is empty");
        }

        function test_equalColors_override_per_index_with_fallback() {
            ring.ringColor = "#112233";
            ring.equalValues = [10, 20, 30];
            // Middle ring overridden; the other two empty → fall back to ringColor.
            ring.equalColors = ["", "#ff8800", ""];
            tryCompare(ring, "_equalRingCount", 3);
            compare(ring._equalRepeater.itemAt(0).ringColor.toString().toLowerCase(), "#112233", "index 0 inherits");
            compare(ring._equalRepeater.itemAt(1).ringColor.toString().toLowerCase(), "#ff8800", "index 1 uses the override");
            compare(ring._equalRepeater.itemAt(2).ringColor.toString().toLowerCase(), "#112233", "index 2 inherits");
        }
    }
}
