import QtQuick
import org.kde.ksysguard.sensors as Sensors
import "../../core/BatteryAggregate.js" as BatteryAggregate

// Plasma source for the battery ring — counterpart of the standalone
// BatteryStatus adapter, satisfying the same `battery` surface from
// ksysguard's power/<id>/chargePercentage and power/<id>/chargeRate
// sensors instead of /sys/class/power_supply.
//
// Discovery: ksysguard identifies each physical battery by its serial or
// UDI tail, not a fixed index. There is no aggregate power/all/chargePercentage
// leaf. So sensor ids are enumerated from a SensorTreeModel (the same
// pattern MetricsBackend uses for CPU cores and GPU devices): a
// power/*/chargePercentage walk collects the battery object prefixes,
// then two Instantiators spawn one Sensor per battery for the percent and
// rate leaves.
//
// System vs peripheral: ksystemstats' power plugin wraps EVERY Solid::Battery,
// which includes wireless mice, keyboards and headsets — so a battery-less
// desktop would otherwise average its mouse and keyboard into a BAT ring.
// Peripherals report capacity/design/charge as 0, verified against the live
// daemon, so `design > 0` separates them AND supplies the capacity weight.
// The test is negative (a peripheral is recognised by its zeros), which makes
// the degraded mode safe: a system battery that reported 0 would be skipped,
// not mistaken for something it isn't. Classification waits for the design
// sensor to go Ready, so a desktop never flashes a ring during warm-up.
//
// A host with no system battery produces zero records → aggregate() returns
// { percent: 0, charging: false, available: false }, so the ring is dropped
// from the strip rather than showing a dead 0% gauge.
//
// Public surface (mirrors the standalone adapter byte-for-byte):
//   battery (readonly property var) — { percent: 0..100, charging: bool,
//                                       available: bool }

Item {
    id: sampler

    readonly property var _chargePercentageId: /^power\/[A-Za-z0-9_.:-]+\/chargePercentage$/

    // Discovered battery object prefixes, e.g. ["power/BAT0", "power/BAT1"].
    property var _batteryIds: []

    // Tick counter: bumped whenever an Instantiator delegate is added/removed
    // or any per-battery sensor value/status changes. Reading it as the
    // first expression in `battery` makes the binding re-evaluate on every
    // change — the standard QML workaround for Instantiator-driven readonly
    // bindings (see platforms/plasma/CLAUDE.md § "tick counter").
    property int _tick: 0

    // Aggregate { percent, charging, available } from all Ready batteries.
    readonly property var battery: {
        sampler._tick;
        var records = [];
        for (var i = 0; i < batteryInst.count; i++) {
            var node = batteryInst.objectAt(i);
            if (!node || node.pctStatus !== Sensors.Sensor.Ready)
                continue;
            var pv = node.pctValue;
            if (typeof pv !== "number" || !isFinite(pv))
                continue;
            // Peripheral (mouse/keyboard/headset) or a design reading we can't
            // trust yet — either way it is not this machine's battery.
            if (node.designStatus !== Sensors.Sensor.Ready)
                continue;
            var design = node.designValue;
            if (typeof design !== "number" || !isFinite(design) || design <= 0)
                continue;
            records.push({
                "percent": pv,
                "weight": design,
                // Every weight here comes from the same sensor, so the unit
                // family trivially agrees (see core/BatteryAggregate.js).
                "weightUnit": "energy",
                // ksysguard chargeRate is signed: + charging, − discharging, 0
                // while full-on-AC (or briefly idle). It exposes no charge-state
                // enum and no AC-online sensor (ksystemstats power.cpp only wraps
                // Solid::Battery). So treat "not actively discharging" (rate ≥ 0)
                // as charging — a full battery on AC reads bright, matching the
                // standalone adapter's status="Full" → charging. Unavoidable edge:
                // a battery idle-at-rest off AC (rate exactly 0) also reads bright.
                "charging": (node.rateStatus === Sensors.Sensor.Ready && typeof node.rateValue === "number" && node.rateValue >= 0)
            });
        }
        return BatteryAggregate.aggregate(records);
    }

    // Walk the SensorTreeModel for power/*/chargePercentage leaves and
    // extract the battery object prefix (e.g. "power/BAT0"). Called on
    // startup and again on every structural tree change.
    function _refresh() {
        var found = [];
        function visit(parent) {
            var rc = (parent === undefined) ? batteryTree.rowCount() : batteryTree.rowCount(parent);
            for (var i = 0; i < rc; i++) {
                var idx = (parent === undefined) ? batteryTree.index(i, 0) : batteryTree.index(i, 0, parent);
                var sid = batteryTree.data(idx, Sensors.SensorTreeModel.SensorId);
                // Anchored: the tree also surfaces regex MATCHER nodes, so a
                // substring test can yield a garbage prefix (same reason
                // classifyDiscoveredIds anchors its disk patterns).
                if (sid && sampler._chargePercentageId.test(sid))
                    found.push(sid.replace("/chargePercentage", ""));
                visit(idx);
            }
        }
        visit(undefined);
        if (JSON.stringify(found) !== JSON.stringify(sampler._batteryIds))
            sampler._batteryIds = found;
    }

    Sensors.SensorTreeModel {
        id: batteryTree
    }

    Component.onCompleted: _refresh()
    Connections {
        target: batteryTree
        function onRowsInserted() {
            sampler._refresh();
        }
        function onRowsRemoved() {
            sampler._refresh();
        }
        function onModelReset() {
            sampler._refresh();
        }
    }

    // One delegate per discovered battery holding BOTH its chargePercentage and
    // chargeRate sensors (rate is signed: ≥0 = not discharging). A single
    // Instantiator keeps the percent/rate pair index-coherent — two parallel
    // Instantiators zipped by index could momentarily differ in count during a
    // model change, dropping a valid-percent battery for one frame.
    Instantiator {
        id: batteryInst
        model: sampler._batteryIds
        delegate: Item {
            required property string modelData
            property alias pctValue: pctSensor.value
            property alias pctStatus: pctSensor.status
            property alias rateValue: rateSensor.value
            property alias rateStatus: rateSensor.status
            property alias designValue: designSensor.value
            property alias designStatus: designSensor.status
            Sensors.Sensor {
                id: pctSensor
                sensorId: parent.modelData + "/chargePercentage"
                onValueChanged: sampler._tick++
                onStatusChanged: sampler._tick++
            }
            Sensors.Sensor {
                id: rateSensor
                sensorId: parent.modelData + "/chargeRate"
                onValueChanged: sampler._tick++
                onStatusChanged: sampler._tick++
            }
            // Design capacity: the system/peripheral discriminant and the
            // multi-battery weight in one reading.
            Sensors.Sensor {
                id: designSensor
                sensorId: parent.modelData + "/design"
                onValueChanged: sampler._tick++
                onStatusChanged: sampler._tick++
            }
        }
        onObjectAdded: sampler._tick++
        onObjectRemoved: sampler._tick++
    }
}
