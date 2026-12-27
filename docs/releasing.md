# Releasing

How a merged PR becomes a released version of the widget.

## Flow overview

```
PR merged with bump:* label
        │
        ▼
.github/workflows/version.yml
        │  bumps metadata.json → KPlugin.Version
        │  commits "chore: bump version to X.Y.Z (<type>)"
        │  infers the platform scope → tags vX.Y.Z[-p|-s]
        │  pushes both to main
        ▼
.github/workflows/release.yml
        │  release job:  builds <plugin-id>-X.Y.Z.plasmoid,
        │                 smoke-tests it, publishes a GitHub Release
        │  appimage job: builds Ring_Monitor-X.Y.Z-x86_64.AppImage,
        │                 attaches it to that same Release
        ▼
KDE Store upload (manual)
   https://www.opendesktop.org/p/2360410
```

So each tagged release carries **two artifacts**: the `.plasmoid` (for
KDE Plasma, also uploaded to the store) and the standalone AppImage (for
every other Linux desktop — issue #7). They split into two jobs so the
fast `.plasmoid` publish isn't coupled to the slower Qt + linuxdeploy
toolchain; the `appimage` job `needs: release` and uploads into the
Release the first job created (`gh release upload … --clobber`, so a
`workflow_dispatch` re-run is idempotent).

**AppImage build.** Driven by `scripts/build-appimage.sh` (the single
source of truth, also run by the `appimage` smoke-build job in
`ci.yml`): CMake `install()` rules stage an AppDir (binary + `.desktop`
+ icon from `packaging/`), then `linuxdeploy` + `linuxdeploy-plugin-qt`
bundle Qt and emit the AppImage. It runs on **ubuntu-22.04 (glibc
2.35)**, not the `fedora:41` container the C++ build job uses — a
Fedora-41 glibc (2.40) AppImage would refuse to start on older targets
(Linux Lite / Ubuntu 24.04). Ubuntu 22.04 ships Qt 6.2 (< the 6.6
`CMakeLists.txt` requires — the rings use `Shape.CurveRenderer`, added
in Qt 6.6), so Qt 6.6 comes from `aqtinstall`.

Because the shared `core/` layer imports `org.kde.kirigami` — which
`linuxdeploy-plugin-qt` does **not** bundle (it ships Qt's own QML
modules only) and which neither aqtinstall nor ubuntu-22.04's apt
provides for Qt 6 — a prior step runs `scripts/build-kirigami6.sh` to
compile Kirigami 6 + ECM from source into the Qt prefix, so the bundling
step can pick it up. A second source-build step, `scripts/build-layer-shell-qt.sh`,
does the same for **layer-shell-qt** (the native wlr-layer-shell window
path, PR C2) — reusing the ECM the Kirigami step installed — and
`build-appimage.sh` then bundles the Qt wayland platform plugin
(`EXTRA_PLATFORM_PLUGINS` / `EXTRA_QT_MODULES`) plus layer-shell-qt's
shell-integration plugin. Both the `ci.yml` and `release.yml` AppImage jobs
run the bundled binary offscreen as a portability smoke-test (exit 124 =
the QML root loaded) and then assert the wayland plugins are present in the
AppDir — the release job refuses to publish on any other outcome.

- `bump:major|minor|patch` → SemVer bump as expected.
- No `bump:*` label on the merged PR → `version.yml` exits cleanly, no
  tag, no release. Useful for tooling-only PRs.

**`metadata.json` `KPlugin.Version` is the single source of truth.**
`version.yml` bumps only that file. The standalone build does NOT
hardcode the version anywhere: `CMakeLists.txt` parses
`KPlugin.Version` out of `metadata.json` at configure time and feeds
it to both `project(VERSION …)` and the `RING_MONITOR_VERSION`
compile definition, which `standalone/main.cpp` passes to
`setApplicationVersion()` (→ `Qt.application.version` → the
standalone About tab's `localVersion`). Never reintroduce a literal
version string in `CMakeLists.txt` or `main.cpp` — it will drift
behind the pipeline (it did, sitting at `0.5.0` while the store/tags
moved on).

**Cadence: bump on user-facing value, from either host.** A change a
user notices — on the **Plasma widget OR the standalone AppImage** —
warrants a bump (`feat:`→minor, `fix:`→patch); the pipeline tags it with
the right platform scope (see below). Internal / tooling / CI / docs /
pure-refactor PRs that deliver nothing to any user ship with no `bump:*`
label.

The earlier "bump only at Plasma milestones; standalone-only work always
`bump:none`" gate is **lifted** (2026-05-31). It existed because every
bump cut a GitHub release ahead of the *manually-uploaded* KDE Store, and
the widget's update badge points Plasma users at that store — so a
standalone release left Plasma store users staring at a perpetual "update
available" that dead-ended on a store with nothing newer. The
platform-scoped tags below (issue #89) fix that at the source: a `-s`
release notifies only standalone users, so it no longer dead-ends Plasma
store users, and standalone features bump normally.

**One residual, Plasma-only:** the KDE Store upload is still manual, so
when you cut a **Plasma-facing** release (`-p` or unsuffixed), plan to
upload the store in the same pass to keep the badge honest. This is no
longer a reason to withhold a bump from standalone work.

The `bump:*` label is applied at PR-creation time by the
`bump-label` skill (auto-picked from commit subjects). Override with
`gh pr edit <n> --remove-label bump:X --add-label bump:Y` if needed.

## Platform-scoped release tags (`-p` / `-s`)

The Plasma widget and the standalone AppImage ship from **one** version
counter and **one** GitHub Release, but the in-widget update check
notifies per platform (issue #89). To tell the two apart without
splitting the version line, `version.yml` suffixes the **git tag** (and
hence the Release name) with the release's platform scope:

| Tag | Scope | Who gets the "update available" badge |
|---|---|---|
| `vX.Y.Z-p` | Plasma-only changes | Plasma users only |
| `vX.Y.Z-s` | standalone-only changes | standalone (AppImage) users only |
| `vX.Y.Z` | both / shared / mixed | everyone |

**The suffix is on the tag/Release only — never in `metadata.json`.**
`KPlugin.Version` stays a clean `X.Y.Z`, so the `.plasmoid` name, the
Release title, the KDE Store version, and both "About" panes are
unaffected. `release.yml` strips the suffix back off when it reads the
version from the tag (`${TAG#v}` then trim `-p`/`-s`); the client
(`core/UpdateCheck.js` `releaseScope`) parses it off the tag at notify
time. The numeric comparison is unaffected either way — `parseSemver`'s
regex isn't end-anchored.

**Scope inference** is `scripts/infer-release-scope.sh`, fed the
cumulative diff since the previous tag (`git diff --name-only
<last-tag>..HEAD` — a release bundles the labelled PR plus every
`bump:none` PR merged since the last tag). It classifies each path:
`platforms/plasma/` + `main.qml` + `config*.qml` + `contents/config/` →
Plasma; `standalone/` + `platforms/standalone/` + `CMakeLists.txt` +
`scripts/build-*` + `packaging/` → standalone; `contents/ui/core/` →
both; everything else (docs, CI, tests, `metadata.json`) → neutral.

**Safety bias.** A suffix is emitted only when the release is
*confidently* single-platform — anything touching shared `core/`, both
platforms, or only neutral files stays **unsuffixed** (notifies
everyone). The rationale: a wrong `-p`/`-s` would *hide* a real update
from the other platform (bad), whereas a missing suffix merely
over-notifies (harmless). The classifier is unit-tested in
`tests/infer-release-scope.test.mjs`.

Today most releases touch `core/` or both adapters, so they stay
unsuffixed and behave exactly as before; the suffix kicks in the first
time a release happens to be single-platform (e.g. a Plasma-only
config-dialog fix → `-p`, and AppImage users aren't pinged for a build
whose standalone code didn't change).

## The `BUMP_TOKEN` secret

`.github/workflows/version.yml` pushes the bump commit and the tag
directly to `main`. The default `GITHUB_TOKEN` runs as
`github-actions[bot]`, which has no bypass for the repository's
branch-protection ruleset → those pushes are rejected.

To unblock, the workflow uses a **`BUMP_TOKEN` repository secret**: a
Personal Access Token (classic) owned by an admin user, scope `repo`
only. The admin's `RepositoryRole id=5` is in the ruleset's bypass
actors list, so the push succeeds while every human (including the
admin via the GitHub UI) still goes through the normal PR + CI flow.

### Rotation

The token's expiration is set to 90 days by convention. When it
expires:

1. Generate a new PAT: https://github.com/settings/tokens →
   *Generate new token (classic)* → name `ring-monitor bump bot`,
   scope `repo`, expiration 90 days.
2. Update the secret:
   https://github.com/manuacl/ring-monitor/settings/secrets/actions →
   click `BUMP_TOKEN` → *Update secret* → paste the new token.
3. Revoke the old one in the PATs page (cleanup).

`version.yml` will fail loudly the first time it runs with an expired
token — the error is unambiguous (`401 Bad credentials` on the push),
no silent broken state.

### Risk profile

A `repo`-scoped PAT can do anything the user can do on the user's
repositories. The mitigations:

- Lives only in encrypted GitHub repository secrets — never logged,
  never echoed by workflows.
- Repository is single-maintainer; no other actor reads/writes
  secrets.
- 90-day expiration limits the window if the token ever leaks
  (accidental paste, screenshot, etc.).
- Scope is `repo` only, not `admin:org` or `delete_repo`.

## Manual release for a missed tag

If `version.yml` ran but the tag wasn't pushed (e.g. before
`BUMP_TOKEN` was set up), the tag is missing on the remote. Two
recovery paths:

1. **Trigger a fresh release via a tiny PR** — open a one-line
   no-op PR (e.g. fix a typo) with the desired `bump:*` label. The
   bump is computed from `metadata.json`'s current value, so a
   missed `vN+1` jump can be recovered by labeling the recovery PR
   with the same `bump:*` level the missed PR carried.
2. **Manual bump locally** — `jq` the metadata.json, commit on a
   branch, open a PR, merge it with the `bump:*` label.

Either way, once the tag exists, `release.yml` runs automatically. If
`release.yml` did not run (e.g. tag was pushed before it landed on
main), trigger it manually:

```
gh workflow run release.yml --field tag=v0.2.0
```

## KDE Store

The widget is published at https://www.opendesktop.org/p/2360410.

**The upload step is manual** — and unavoidably so for now. The OCS
(Open Collaboration Services) API that opendesktop.org / Pling exposes
is read-only: write endpoints for content uploads have never been
shipped. Pling administrators confirmed this most recently in
[September 2023](https://forum.opendesktop.org/t/there-is-a-way-to-setup-a-continuous-deployment-from-a-app-in-pling/18876),
and the OCS API documentation page makes the same point. No GitHub
Action exists for this reason — the root cause is server-side.

So the upload is a manual three-click procedure (the release body ends
with a one-line link to the store page — see the note below):

1. Open the GitHub Release for the version (e.g.
   `https://github.com/manuacl/ring-monitor/releases/tag/vX.Y.Z`).
2. Download the `.plasmoid` from the assets, go to
   `https://www.opendesktop.org/p/2360410`, log in, click **Edit**.
3. Upload the file, set version = `X.Y.Z`, paste the release notes (the
   user-facing summary at the top of the GitHub Release) into the
   changelog field. Save.

**Upload the file itself, never a link to the GitHub asset.** The store also
accepts a URL, but a version added that way may never reach Discover and
"Get New Widgets": v0.13.0 and v0.14.1 were links and got 6 downloads each,
until v0.15.0 was uploaded as a file. If you added a link by mistake, delete
that entry **before** uploading the file, otherwise the store appends a
timestamp to the file name (harmless, but untidy). To check what the store
holds, read `https://www.opendesktop.org/p/2360410/loadFiles`: a link has
`tags: "link##…"` and no `md5sum`.

Even with a proper upload, expect up to an hour before Plasma offers the new
version. The `<version>` field of
`https://api.kde-look.org/ocs/v1/content/data/2360410` shows what the store
currently announces.

The **release body** (`release.yml` § "Compose release body") leads with
the version's **user-facing CHANGELOG summary** — the `## [X.Y.Z]`
Added/Changed/Fixed block, extracted from `CHANGELOG.md` (everything
above its `### Technical`/`### Other` detail) — followed by GitHub's
auto-generated "What's Changed" PR list. So the bump-labelled PR must
carry that `## [X.Y.Z]` section (see [config-dialog / changelog cadence];
a missing summary leaves the release body with only the PR list). The
multi-line KDE Store helper block was removed from the body (2026-05-31);
since 2026-10-30 a single `**KDE Store:**` link closes it instead, except
on a standalone-only (`-s`) release, which ships no `.plasmoid`.

If Pling ships write endpoints in the future, replace the "Compose
release body" step in `release.yml` with a real upload call.
