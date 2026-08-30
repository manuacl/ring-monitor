// Shared battery aggregation — combines multiple batteries into one ring value.
//
// Both the Plasma and standalone backends expose one or more battery records;
// this module folds them into a single { percent, charging, available } result
// so the ring binding is identical on both platforms.
//
// Shared by BOTH platform backends (lives in core/): the Plasma adapter reads
// org.kde.solid / UPower D-Bus sensors, the standalone adapter parses
// /sys/class/power_supply/BAT*/ via BatteryStatus.js — but the combination
// logic is the same, so it is written and tested once here.
//
// Dual-loaded by QML (`import "BatteryAggregate.js" as BatteryAggregate`) and
// Node (module.exports shim at the bottom). No `.pragma library`.
//
// Public surface:
//   aggregate(records)  — { percent, charging, available }

function _hasUsableWeight(r) {
    return typeof r.weight === "number" && isFinite(r.weight) && r.weight > 0;
}

function _arithmeticMean(valid) {
    var sum = 0;
    for (var i = 0; i < valid.length; i++) {
        sum += valid[i].percent;
    }
    return sum / valid.length;
}

// Capacity-weighted mean of record.percent, weighted by record.weight.
//
// Degrades to an arithmetic mean over the WHOLE fold when the weights can't be
// trusted, rather than per record. Two ways they can't:
//
//   - a record has no usable weight. Zeroing just that record's weight keeps it
//     counted as present while contributing nothing, so a 3 Wh + 72 Wh pack
//     where one side exposes no capacity file reported essentially the other
//     battery alone.
//   - the records disagree on `weightUnit`. energy_full is µWh and charge_full
//     is µAh; a fold mixing them compares magnitudes with no common scale
//     (~5e7 against ~4e6), which silently reduces one battery to a rounding
//     error. Hosts that read one source for every battery leave the field
//     unset, which trivially agrees.
function _weightedPercent(valid) {
    var unit = String(valid[0].weightUnit || "");
    var totalWeight = 0;

    for (var i = 0; i < valid.length; i++) {
        if (!_hasUsableWeight(valid[i]))
            return _arithmeticMean(valid);
        if (String(valid[i].weightUnit || "") !== unit)
            return _arithmeticMean(valid);
        totalWeight += valid[i].weight;
    }

    if (totalWeight <= 0)
        return _arithmeticMean(valid);

    var sum = 0;
    for (var j = 0; j < valid.length; j++) {
        sum += valid[j].percent * (valid[j].weight / totalWeight);
    }
    return sum;
}

// Combine an array of { percent, weight, weightUnit, charging } records into one
// ring value. weightUnit is optional — see _weightedPercent.
// Returns { percent: number, charging: boolean, available: boolean }.
//
// available  — true only when records is a non-empty array of valid entries.
// percent    — weight-weighted mean, clamped to [0, 100]. Records with
//              non-finite percent are ignored; if all are invalid, available=false.
// charging   — true if ANY record reports charging (laptop plugged in).
function aggregate(records) {
    if (!records || typeof records.length !== "number" || records.length === 0) {
        return { percent: 0, charging: false, available: false };
    }

    var valid = [];
    var anyCharging = false;

    for (var i = 0; i < records.length; i++) {
        var r = records[i];
        if (!r) continue;
        if (typeof r.percent !== "number" || !isFinite(r.percent)) continue;
        valid.push(r);
        if (r.charging === true) anyCharging = true;
    }

    if (valid.length === 0) {
        return { percent: 0, charging: false, available: false };
    }

    var raw = _weightedPercent(valid);
    var clamped = raw < 0 ? 0 : (raw > 100 ? 100 : raw);

    return { percent: clamped, charging: anyCharging, available: true };
}

if (typeof module !== "undefined" && module.exports) {
    module.exports = {
        aggregate: aggregate,
    };
}
