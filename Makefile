APP := build/ClaudiusIsland.app
DESKTOP_APP := $(HOME)/Desktop/Claudius Island.app

.PHONY: build test bundle icon-check run desktop clean

build:
	swift build

test:
	swift test

icon-check:
	swift test --filter IconTests

bundle:
	swift build -c release
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp .build/release/ClaudiusIsland $(APP)/Contents/MacOS/ClaudiusIsland
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	cp Resources/AppIcon.icns $(APP)/Contents/Resources/AppIcon.icns
	codesign --force --sign - $(APP)
	@echo $(APP)

run: bundle
	open $(APP)

desktop: bundle
	rm -rf "$(DESKTOP_APP)"
	cp -R "$(APP)" "$(DESKTOP_APP)"
	@echo "$(DESKTOP_APP)"

clean:
	rm -rf .build build
