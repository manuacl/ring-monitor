import QtQuick
import QtTest
import "../../contents/ui/platforms/standalone" as Standalone

// TODO: flesh out behavioural assertions for CpuTempPath (smoke stub from the
// finish-branch audit): hwmon resolution, thermal fallback and injected reader.
Item {
    width: 1
    height: 1

    Standalone.CpuTempPath {
        id: subject
    }

    TestCase {
        name: "CpuTempPath"
        when: windowShown

        function test_smoke() {
            verify(subject);
        }
    }
}
