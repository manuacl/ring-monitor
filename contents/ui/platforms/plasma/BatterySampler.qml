import QtQuick
import org.kde.ksysguard.sensors as Sensors
import org.kde.plasma.plasma5support as P5Support
import "../../core/BatteryAggregate.js" as BatteryAggregate

// Plasma source for the battery ring — counterpart of the standalone
// BatteryStatus adapter, satisfying the same `battery` surface from
// ksysguard's power/<id>/{chargePercentage,design} sensors and the
// powermanagement DataEngine's overall battery State instead of sysfs.
//
// Discovery: ksysguard identifies each physical battery by its serial or
// UDI tail, not a fixed index. There is no aggregate power/all/chargePercentage
// leaf. So sensor ids are enumerated from a SensorTreeModel (the same
// pattern MetricsBackend uses for CPU cores and GPU devices): a
// power/*/chargePercentage walk collects the battery object prefixes,
// then one Instantiator holds the percent and design Sensors per battery.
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

    // Overall system-battery state from the powermanagement DataEngine.
    // `Battery`/`State` already ORs `isPowerSupply()` batteries and ignores
    // peripherals, matching this sampler's system-battery set. ksysguard's
    // signed chargeRate is not portable: Solid::Battery::energyRate() can be
    // positive both charging and discharging, and ksystemstats reports it
    // negative while charging on some laptops.
    property string _powerState: ""
    readonly property bool _powerCharging: _powerState === "Charging" || _powerState === "FullyCharged"

    P5Support.DataSource {
        id: powerSource
        engine: "powermanagement"
        connectedSources: ["Battery"]
        onNewData: function (source, data) {
            if (source === "Battery")
                sampler._powerState = data && data.State ? String(data.State) : "";
        }
    }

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
        sampler._powerCharging;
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
                // Charging or full plugged-in matches standalone's
                // status="Charging"/"Full" → charging.
                "charging": sampler._powerCharging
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

    Timer {
        id: refreshTimer
        interval: 0
        onTriggered: sampler._refresh()
    }

    Component.onCompleted: _refresh()
    Connections {
        target: batteryTree
        function onRowsInserted() {
            refreshTimer.restart();
        }
        function onRowsRemoved() {
            refreshTimer.restart();
        }
        function onModelReset() {
            refreshTimer.restart();
        }
    }

    // One delegate per discovered battery holding its chargePercentage and
    // design sensors (the single Instantiator keeps them index-coherent; two
    // parallel Instantiators could differ in count mid model change and drop a
    // valid-percent battery for a frame).
    Instantiator {
        id: batteryInst
        model: sampler._batteryIds
        delegate: Item {
            required property string modelData
            property alias pctValue: pctSensor.value
            property alias pctStatus: pctSensor.status
            property alias designValue: designSensor.value
            property alias designStatus: designSensor.status
            Sensors.Sensor {
                id: pctSensor
                sensorId: modelData + "/chargePercentage"
                onValueChanged: sampler._tick++
                onStatusChanged: sampler._tick++
            }
            // Design capacity: the system/peripheral discriminant and the
            // multi-battery weight in one reading.
            Sensors.Sensor {
                id: designSensor
                sensorId: modelData + "/design"
                onValueChanged: sampler._tick++
                onStatusChanged: sampler._tick++
            }
        }
        onObjectAdded: sampler._tick++
        onObjectRemoved: sampler._tick++
    }
}
