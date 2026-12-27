import { test } from "node:test";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import assert from "node:assert";

const __dirname = dirname(fileURLToPath(import.meta.url));
const SCRIPT = readFileSync(join(__dirname, "..", "scripts", "build-kirigami6.sh"), "utf8");

test("SCENARIO: AppImage settings dialog unreadable on a dark scheme (#182)", () => {
    // Kirigami < 6.8.0 can't load its desktop Theme.qml (KDE bug 491294):
    // Kirigami.Theme then stays light while the controls follow the dark
    // system palette.
    const match = SCRIPT.match(/KIRIGAMI_VERSION:-v(\d+)\.(\d+)\.\d+/);
    assert.ok(match, "build-kirigami6.sh must pin a default KIRIGAMI_VERSION");
    const [major, minor] = match.slice(1).map(Number);
    assert.ok(major > 6 || (major === 6 && minor >= 8), `bundled Kirigami must be >= 6.8.0, got ${match[0]}`);
});
