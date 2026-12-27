import QtQuick
import QtTest
import "../../contents/ui/core" as Ui

// Tests for UpdateBadge.qml — the dot pulses a finite number of times, comes
// back to full opacity, and never moves when animations are off.
Item {
    width: 100
    height: 100

    Ui.UpdateBadge {
        id: badge
        anchors.centerIn: parent
        width: 10
        baseOpacity: 0.8
        visible: false
    }

    SignalSpy {
        id: clickSpy
        target: badge
        signalName: "clicked"
    }

    TestCase {
        name: "UpdateBadge"
        when: windowShown

        property int shippedLoops

        function initTestCase() {
            shippedLoops = badge._pulseAnimation.loops;
        }

        // One cycle instead of the shipped count, to keep the test short.
        function playOnePulse() {
            badge._pulseAnimation.loops = 1;
            badge.visible = true;
            verify(badge._pulseAnimation.running);
            tryVerify(() => badge.opacity < 0.7);
            tryVerify(() => !badge._pulseAnimation.running);
        }

        function init() {
            badge.visible = false;
            badge.animationsEnabled = true;
            badge._pulseAnimation.loops = shippedLoops;
            clickSpy.clear();
        }

        // SCENARIO (#184): the pulse looped forever, so a pending update kept
        // the GPU drawing at the refresh rate even with every value still.
        function test_SCENARIO_pulse_ends_and_leaves_the_dot_fully_visible() {
            verify(shippedLoops > 0, "Animation.Infinite is negative");
            playOnePulse();
            fuzzyCompare(badge.opacity, 0.8, 0.0001);
        }

        function test_pulse_plays_again_when_the_badge_comes_back() {
            playOnePulse();
            badge.visible = false;
            badge.visible = true;
            verify(badge._pulseAnimation.running);
        }

        function test_animations_off_mid_pulse_restores_full_opacity() {
            badge.visible = true;
            tryVerify(() => badge.opacity < 0.7);
            badge.animationsEnabled = false;
            verify(!badge._pulseAnimation.running);
            fuzzyCompare(badge.opacity, 0.8, 0.0001);
        }

        function test_animations_off_never_pulses() {
            badge.animationsEnabled = false;
            badge.visible = true;
            verify(!badge._pulseAnimation.running);
        }

        function test_click_is_forwarded() {
            badge.visible = true;
            mouseClick(badge);
            compare(clickSpy.count, 1);
        }
    }
}
