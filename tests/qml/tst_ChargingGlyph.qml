import QtQuick
import QtTest
import "../../contents/ui/core" as Ui

// Tests for ChargingGlyph.qml — the monochrome vector bolt follows the
// centre readout's font size/color/opacity and anchors above it.
Item {
    width: 200
    height: 200

    Text {
        id: target
        x: 50
        y: 100
        width: 80
        height: 30
        text: "42%"
        color: "#112233"
        opacity: 0.8
        font.pixelSize: 20
    }

    Ui.ChargingGlyph {
        id: glyph
        target: target
    }

    TestCase {
        name: "ChargingGlyph"
        when: windowShown

        function test_geometry_and_theme_follow_target() {
            compare(glyph.width, glyph.height);
            compare(glyph.height, Math.round(target.font.pixelSize * 0.55));
            compare(glyph.color, target.color);
            compare(glyph.opacity, target.opacity);
            fuzzyCompare(glyph.x + glyph.width / 2, target.x + target.width / 2, 0.5);
            verify(glyph.y + glyph.height <= target.y + 0.5);
        }
    }
}
