APP_NAME     = Imperator Island
BINARY_NAME  = ImperatorIsland
APP         := build/$(BINARY_NAME).app
DESKTOP_APP := $(HOME)/Desktop/$(APP_NAME).app
INSTALLED_APP := /Applications/$(APP_NAME).app
DIST         = dist
ZIP          = $(DIST)/Imperator-Island-$(VERSION).zip
BUILD_NUMBER = $(shell git rev-list --count HEAD 2>/dev/null || echo 1)
# `release` commits before it tags, but every variable expands first, so the tagged
# build needs the count plus that commit.
RELEASE_BUILD_NUMBER = $(shell n=$$(git rev-list --count HEAD 2>/dev/null) && echo $$((n + 1)) || echo 1)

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
# --gallery, --settings). A release never has them: see Sources/ImperatorIslandApp/Probes.swift.
PROBE_FLAGS = $(if $(PROBES),-Xswiftc -DPROBES)
# The hardened runtime keeps other programs from loading their code into this one, which
# would then read everything that Full Disk Access opens.
CODESIGN      = codesign --force --options runtime --sign "$(SIGN_IDENTITY)"

NOTES ?= Imperator Island shows incoming notifications as a pill that grows out of the \
menu bar, with the whole list one gesture away.
GATEKEEPER = Signed with a self-signed certificate and not notarized, so \
Gatekeeper blocks the first launch: open the app once, choose Done, then choose Open \
Anyway in System Settings, Privacy & Security, or run \
\`xattr -dr com.apple.quarantine \"/Applications/$(APP_NAME).app\"\`. \
Grant Full Disk Access to the app once, then relaunch it.

.PHONY: build test bundle run desktop install uninstall clean identity-check check-version dist release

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

check-version:
	@test -n "$(VERSION)" || { echo "Usage: make $(MAKECMDGOALS) VERSION=1.0.0"; exit 1; }

# Build a distributable zip for Apple silicon. Touches nothing in git, nothing on the remote.
# The version goes into the built bundle only, not into the source plist, so a test zip
# reports the version it will ship as without dirtying the working tree. Editing the
# plist breaks the signature, so the bundle is signed again.
dist: check-version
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

# Bump version, commit, tag, push, publish the GitHub release with the zip attached.
# Irreversible: only on Goran's word. `make dist` first, and test the zip.
release: check-version
	@git rev-parse --verify -q HEAD >/dev/null || { echo "No commits yet: commit the source first."; exit 1; }
	@test -z "$$(git status --porcelain)" || { echo "Working tree not clean (untracked files count): commit first."; exit 1; }
	/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(VERSION)" Resources/Info.plist
	/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(RELEASE_BUILD_NUMBER)" Resources/Info.plist
	$(MAKE) dist VERSION=$(VERSION) BUILD_NUMBER=$(RELEASE_BUILD_NUMBER)
	git add Resources/Info.plist
	git commit -m "Release v$(VERSION)"
	git tag -a v$(VERSION) -m "$(APP_NAME) $(VERSION)"
	git push origin HEAD
	git push origin v$(VERSION)
	gh release create v$(VERSION) \
		--title "$(APP_NAME) $(VERSION)" \
		--notes "$(NOTES) $(GATEKEEPER)" \
		"$(ZIP)#$(APP_NAME) $(VERSION) (macOS)"
	@echo "Released v$(VERSION)"
