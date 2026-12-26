APP_NAME     = Imperator Island
BINARY_NAME  = ImperatorIsland
APP         := build/$(BINARY_NAME).app
DESKTOP_APP := $(HOME)/Desktop/$(APP_NAME).app
INSTALLED_APP := /Applications/$(APP_NAME).app
DIST         = dist
ZIP          = $(DIST)/Imperator-Island-$(VERSION).zip

# AppKit draws the generation of a control that the `sdk` field in the binary names.
# SwiftPM fills that field with the minimum from Package.swift, not with the SDK it
# compiled against, so the real SDK is stamped here and the minimum is left alone.
MIN_MACOS   := $(shell /usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" Resources/Info.plist)
SDK_VERSION ?= $(shell xcrun --sdk macosx --show-sdk-version)
SDK_STAMP    = -Xlinker -platform_version -Xlinker macos -Xlinker $(MIN_MACOS) -Xlinker $(SDK_VERSION)

# A fixed identity, not ad-hoc. TCC keys a Full Disk Access grant to the bundle path
# plus the signing requirement, and an ad-hoc signature has the cdhash in its
# requirement, so every rebuild is a different app and the grant is dropped. With a
# real certificate the requirement names the certificate, so the grant survives.
# Override on the command line when the identity has another name:
#   make bundle SIGN_IDENTITY="Apple Development: ..."
# `SIGN_IDENTITY=-` signs ad hoc, for a build that only has to run: the Full Disk Access
# grant then has to be given again after every rebuild.
SIGN_IDENTITY ?= Imperator Dev
# `make bundle PROBES=1` compiles in the developer probe flags (--probe-*, --samples,
# --gallery, --settings, --panel). A release never has them, `ship-check` sees to that: see
# Sources/ImperatorIslandApp/Probes.swift.
PROBE_FLAGS = $(if $(PROBES),-Xswiftc -DPROBES)
# The hardened runtime keeps other programs from loading their code into this one, which
# would then read everything that Full Disk Access opens.
CODESIGN      = codesign --force --options runtime --sign "$(SIGN_IDENTITY)"

NOTES ?= Imperator Island shows incoming notifications as a pill that grows out of the \
menu bar, with the whole list one gesture away. Clear all no longer makes the widgets on \
the desktop blink. The island now uses Notification Center's own Clear All button, out of \
sight, and nothing restarts. This needs Accessibility. Without it, Clear all restarts \
Notification Center as before. Notifications that arrive in a burst after a clear are all \
shown. A click on the only new notification in Notification Center now opens the exact \
chat. The Try again button is no longer cut off when a clear fails while the empty list \
is open.
GATEKEEPER = Signed with a self-signed certificate and not notarized, so \
Gatekeeper blocks the first launch: open the app once, choose Done, then choose Open \
Anyway in System Settings, Privacy & Security, or run \
\`xattr -dr com.apple.quarantine \"/Applications/$(APP_NAME).app\"\`. \
Grant Full Disk Access to the app once, then relaunch it.
RELEASE_NOTES = $(NOTES) $(GATEKEEPER)

.PHONY: build test bundle run desktop install uninstall clean identity-check ship-check dist

build:
	swift build $(PROBE_FLAGS)

test:
	swift test

identity-check:
	@if [ "$(SIGN_IDENTITY)" = "-" ]; then \
		echo "warning: ad hoc signing. macOS drops the Full Disk Access grant on every rebuild."; \
		exit 0; \
	fi; \
	security find-identity -v -p codesigning | grep -qF "$(SIGN_IDENTITY)" || { \
		echo "error: no code signing identity named '$(SIGN_IDENTITY)'"; \
		echo "Available:"; \
		security find-identity -v -p codesigning | sed 's/^/  /'; \
		exit 1; \
	}

bundle: identity-check
	swift build -c release $(SDK_STAMP) $(PROBE_FLAGS)
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp "$$(swift build -c release --show-bin-path)/$(BINARY_NAME)" $(APP)/Contents/MacOS/$(BINARY_NAME)
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	cp Resources/AppIcon.icns $(APP)/Contents/Resources/AppIcon.icns
	$(CODESIGN) $(APP)
	codesign --verify --strict $(APP)
	@echo $(APP)

run: bundle
	open $(APP)

desktop: bundle
	rm -rf "$(DESKTOP_APP)"
	cp -R "$(APP)" "$(DESKTOP_APP)"
	@echo "$(DESKTOP_APP)"

# The copy in /Applications is the one to use. Its path does not change between
# builds, so the Full Disk Access grant given to it keeps working after each
# `make install`. Quit by exact process name first: a running copy would keep its
# menu bar item and you would end up with two islands.
install: bundle
	-pkill -x $(BINARY_NAME) 2>/dev/null
	sleep 1
	rm -rf "$(INSTALLED_APP)"
	cp -R "$(APP)" "$(INSTALLED_APP)"
	codesign --verify --strict "$(INSTALLED_APP)"
	@echo "$(INSTALLED_APP)"
	@echo "Grant Full Disk Access to it once, in System Settings, Privacy & Security, Full Disk Access."

uninstall:
	-pkill -x $(BINARY_NAME) 2>/dev/null
	rm -rf "$(INSTALLED_APP)"
	@echo "Removed $(INSTALLED_APP)"

clean:
	rm -rf .build build dist

# A probe flag can empty the real Notification Center, and an ad hoc signature drops every
# user's Full Disk Access grant, so neither may leave this Mac.
ship-check:
	@test -z "$(PROBES)" || { echo "PROBES is set: a release never has the probe flags."; exit 1; }
	@test "$(SIGN_IDENTITY)" != "-" || { echo "SIGN_IDENTITY=- signs ad hoc: a release needs a certificate."; exit 1; }

# Build a distributable zip for Apple silicon. Touches nothing in git, nothing on the remote.
# The version goes into the built bundle only, not into the source plist, so a test zip
# reports the version it will ship as without dirtying the working tree. Editing the
# plist breaks the signature, so the bundle is signed again.
dist: check-version ship-check $(if $(RELEASE_TESTED),,test)
	$(MAKE) bundle
	@mkdir -p $(DIST)
	rm -f "$(ZIP)"
	/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(VERSION)" "$(APP)/Contents/Info.plist"
	/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(BUILD_NUMBER)" "$(APP)/Contents/Info.plist"
	$(CODESIGN) "$(APP)"
	rm -rf "$(DIST)/stage"
	mkdir -p "$(DIST)/stage"
	cp -R "$(APP)" "$(DIST)/stage/$(APP_NAME).app"
	ditto -c -k --sequesterRsrc --keepParent "$(DIST)/stage/$(APP_NAME).app" "$(ZIP)"
	rm -rf "$(DIST)/stage"
	@echo "Packaged: $(ZIP)"

# check-version, and release: bump the version, commit, tag, push and publish the GitHub
# release with the zip attached. Irreversible: only on Goran's word. `make dist` first,
# and test the zip.
include imperator.mk
# The tests run once, before the version is stamped: the `dist` inside `release` leaves them out.
release: export RELEASE_TESTED = 1
release: ship-check test
