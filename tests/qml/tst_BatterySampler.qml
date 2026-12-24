import QtQuick
import QtTest
import "../../contents/ui/platforms/standalone" as Standalone

// TODO: flesh out behavioural assertions for BatterySampler (smoke stub from
// the finish-branch audit): discovery, sample() folding and availability.
Item {
    width: 1
    height: 1

    Standalone.BatterySampler {
        id: subject
    }

    TestCase {
        name: "BatterySampler"
        when: windowShown

        function test_smoke() {
            verify(subject);
        }
    }
}
