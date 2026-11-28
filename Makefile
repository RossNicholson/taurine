.PHONY: generate build run test clean release dmg screenshots icon

generate:
	@xcodegen generate >/dev/null

# Build and open a development copy. It's signed with the Developer ID (like
# releases), so macOS remembers the folder access you grant it between builds.
# The test host is a Debug copy of the app. Unregister it afterwards, so
# Spotlight and taurine:// links never open it instead of the installed app.
LSREGISTER := /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
FORGET_DEBUG = @$(LSREGISTER) -u "$(CURDIR)/build/dd/Build/Products/Debug/Taurine.app" 2>/dev/null || true

run: generate
	@xcodebuild -project Taurine.xcodeproj -scheme Taurine -configuration Debug \
		-destination 'platform=macOS' -derivedDataPath build/dd \
		CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Developer ID Application" \
		DEVELOPMENT_TEAM=5HQ5V9NP82 OTHER_CODE_SIGN_FLAGS="--timestamp=none" -quiet build
	@pkill -x Taurine || true
	@sleep 1
	@open build/dd/Build/Products/Debug/Taurine.app

build: generate
	@xcodebuild -project Taurine.xcodeproj -scheme Taurine -configuration Debug \
		-destination 'platform=macOS' -derivedDataPath build/dd CODE_SIGNING_ALLOWED=NO -quiet build

# Run the unit tests (parsing, triggers, the controller, and a few that read the real Mac).
test: generate
	@xcodebuild test -project Taurine.xcodeproj -scheme Taurine -destination 'platform=macOS' \
		-derivedDataPath build/dd CODE_SIGNING_ALLOWED=NO -quiet
	$(FORGET_DEBUG)

clean:
	rm -rf build Taurine.xcodeproj

# Ship a release: bump version, commit, tag, push -> CI builds/notarizes/publishes.
#   make release VERSION=1.2.3
release:
	@test -n "$(VERSION)" || { echo "usage: make release VERSION=x.y.z"; exit 1; }
	@scripts/cut-release.sh $(VERSION)

# Build a local notarized test DMG (does not publish).
dmg:
	@scripts/release.sh

# Renders the panel and its popovers with demo timers and triggers into build/screenshots,
# for the README and website and for checking the design.
screenshots: generate
	@SCREENSHOTS="$(CURDIR)/build/screenshots" TEST_RUNNER_SCREENSHOTS="$(CURDIR)/build/screenshots" \
		xcodebuild test -project Taurine.xcodeproj -scheme Taurine -destination 'platform=macOS' \
		-derivedDataPath build/dd CODE_SIGNING_ALLOWED=NO -only-testing:TaurineTests/ScreenshotTests -quiet
	$(FORGET_DEBUG)
	@echo "Screenshots in build/screenshots"

# Redraws the app icon from the mascot into the asset catalog.
icon: generate
	@TEST_RUNNER_ICON_DIR="$(CURDIR)/Taurine/Assets.xcassets/AppIcon.appiconset" \
		xcodebuild test -project Taurine.xcodeproj -scheme Taurine -destination 'platform=macOS' \
		-derivedDataPath build/dd CODE_SIGNING_ALLOWED=NO -only-testing:TaurineTests/ScreenshotTests/testAppIcon -quiet
	$(FORGET_DEBUG)
	@echo "Icon written to Taurine/Assets.xcassets/AppIcon.appiconset"
