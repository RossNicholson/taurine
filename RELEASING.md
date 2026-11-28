# Releasing Taurine

Releases are automated. **One command:**

```
make release VERSION=1.2.3
```

That bumps the version, commits, tags `v1.2.3`, and pushes. GitHub Actions then
builds, **signs**, **notarizes**, **staples**, publishes the GitHub release, and
bumps the Homebrew cask — then re-downloads the asset and verifies its sha256 +
notarization before declaring success.

**Don't** run `scripts/release.sh --publish` by hand: pushing a tag already
triggers CI, which is the single source of truth. To build a local notarized
test DMG, use `make dmg` (or `scripts/release.sh` with no arguments).

## Why this is hard to get wrong
- `make release` refuses to run on a dirty tree, off `main`, with a malformed
  version, or a tag that already exists.
- CI fails fast with a clear message if any required secret is missing.
- CI aborts if the pushed tag doesn't match the version that was actually built.
- Notarization is a hard gate — an un-notarized build cannot ship.
- The publish step is idempotent (safe to re-run after a transient failure).
- After publishing, CI re-downloads the asset and checks its sha256 + notarization.

## Required repo secrets
Settings → Secrets and variables → Actions. The same six are used by BrewDock,
ClawdBar, Mop Up, KeyBar, Repo Radar, MacPing and Taurine:

| Secret | What it is |
|---|---|
| `DEVELOPER_ID_P12_BASE64` | base64 of the Developer ID Application `.p12` |
| `P12_PASSWORD` | the `.p12` export password |
| `NOTARY_API_KEY_P8_BASE64` | base64 of the App Store Connect `.p8` |
| `NOTARY_KEY_ID` | the notary key's ID |
| `NOTARY_ISSUER_ID` | the notary issuer ID |
| `TAP_PUSH_TOKEN` | fine-grained PAT, `contents:write` on `RossNicholson/homebrew-tap` only. One token, "Homebrew tap push (all apps)", is shared by all the Mac apps; it expires 17 Oct 2027 |

## Before the first release
The tap needs a `taurine` cask (`Casks/taurine.rb` in RossNicholson/homebrew-tap).
The `binary` line puts the `taurine` command line tool on the PATH:

```ruby
cask "taurine" do
  version "0.1.0"
  sha256 "REPLACED_BY_CI"

  url "https://github.com/RossNicholson/taurine/releases/download/v#{version}/Taurine-#{version}.dmg"
  name "Taurine"
  desc "Keeps your Mac awake: timers, triggers, command line and closed-lid mode"
  homepage "https://github.com/RossNicholson/taurine"

  depends_on macos: ">= :sonoma"

  app "Taurine.app"
  binary "#{appdir}/Taurine.app/Contents/Helpers/taurine"

  uninstall quit:       "com.rossnicholson.Taurine",
            launchctl:  "com.rossnicholson.Taurine.Helper"

  zap trash: [
    "~/Library/Application Support/Taurine",
    "~/Library/Preferences/com.rossnicholson.Taurine.plist",
  ]
end
```

## The app has three signed pieces
`Taurine.app`, `Contents/MacOS/TaurineHelper` (the closed-lid helper, run by
launchd as root) and `Contents/Helpers/taurine` (the command line tool). The
release script checks all three are Developer ID signed with the hardened
runtime before notarizing. The helper only accepts connections from Taurine
signed by team 5HQ5V9NP82, and Taurine only talks to a helper signed the same way.
