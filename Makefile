APP := build/ImperatorIsland.app
DESKTOP_APP := $(HOME)/Desktop/Imperator Island.app
INSTALLED_APP := /Applications/Imperator Island.app

# A fixed identity, not ad-hoc. TCC keys a Full Disk Access grant to the bundle path
# plus the signing requirement, and an ad-hoc signature has the cdhash in its
# requirement, so every rebuild is a different app and the grant is dropped. With a
# real certificate the requirement names the certificate, so the grant survives.
# Override on the command line when the identity has another name:
#   make bundle SIGN_IDENTITY="Apple Development: ..."
SIGN_IDENTITY ?= Imperator Dev

.PHONY: build test bundle run desktop install uninstall clean identity-check

build:
	swift build

test:
	swift test

identity-check:
	@security find-identity -v -p codesigning | grep -qF "$(SIGN_IDENTITY)" || { \
		echo "error: no code signing identity named '$(SIGN_IDENTITY)'"; \
		echo "Available:"; \
		security find-identity -v -p codesigning | sed 's/^/  /'; \
		exit 1; \
	}

bundle: identity-check
	swift build -c release
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp .build/release/ImperatorIsland $(APP)/Contents/MacOS/ImperatorIsland
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	cp Resources/AppIcon.icns $(APP)/Contents/Resources/AppIcon.icns
	codesign --force --sign "$(SIGN_IDENTITY)" $(APP)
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
	-pkill -x ImperatorIsland 2>/dev/null
	sleep 1
	rm -rf "$(INSTALLED_APP)"
	cp -R "$(APP)" "$(INSTALLED_APP)"
	codesign --verify --strict "$(INSTALLED_APP)"
	@echo "$(INSTALLED_APP)"
	@echo "Grant Full Disk Access to it once, in System Settings, Privacy and Security."

uninstall:
	-pkill -x ImperatorIsland 2>/dev/null
	rm -rf "$(INSTALLED_APP)"
	@echo "Removed $(INSTALLED_APP)"

clean:
	rm -rf .build build
