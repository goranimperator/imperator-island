# Gates: Imperator Island review fixes and brand parity

Scope: fix every finding from the 2026-12-12 review, bring the app up to the Imperator brand the sibling apps follow, then review the result again and fix what that finds. A gate is met only when its CHECK exits zero and its EXPECT matches. Gates that read the built bundle need the "Imperator Dev" signing identity in the login keychain.

- [x] G0: this ledger states outcomes that can fail
  CHECK: node ~/.claude/skills/unlazy/scripts/gate-lint.mjs GATES.md
  EXPECT: LINT OK
  EVIDENCE: automatic-evidence=v1; definition-sha256=a41fef8f596f4e5c7c25232674d9c7ccaab240103290ce5390f33c8d97fb793b; exit=0; EXPECT=matched; output-sha256=144333dadd40d5721916ec29a23e30ba2f3abd4d3523a63cf5269f8e8b578fe3; output-bytes=507; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G1: the core library builds in Swift 6 mode
  CHECK: swift build --target IslandCore 2>&1
  EXPECT: Build complete!
  EVIDENCE: automatic-evidence=v1; definition-sha256=0b7abada4a768fe67b3f2880f7c31ada3ccd9ad6c2e1c74dbf4309014cb0116c; exit=0; EXPECT=matched; output-sha256=6c24c0580dcd0cbb9e889d933b75b019bf87be8ca0267bc597d25e17a468a687; output-bytes=127; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G2: the app builds in Swift 6 mode
  CHECK: swift build 2>&1
  EXPECT: Build complete!
  EVIDENCE: automatic-evidence=v1; definition-sha256=7e95937daca3ce9bc2712ffe6530415fab7ce09f5567be378f4534cd4b6f9a9b; exit=0; EXPECT=matched; output-sha256=81126201083910e5171e2ec3c8ce5e18e3effaf5c34c9a1d55b452fb4860977e; output-bytes=290; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G3: every test passes, whatever the count
  CHECK: swift test 2>&1
  EXPECT: /Test run with [1-9]\d* tests in [1-9]\d* suites passed/
  EVIDENCE: automatic-evidence=v1; definition-sha256=974cd9baafd98297546fad7eef7fa0f8e90e1ee2971863b53c704a5180dfdf8f; exit=0; EXPECT=matched; output-sha256=be97953b2d780b241697c65a34fd97a1b20d59a9db1b2ea788f65e3b9f8708ed; output-bytes=22653; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G4: the bundled binary is stamped with the macOS 27.2 SDK
  CHECK: make bundle >/dev/null 2>&1 && otool -l build/ImperatorIsland.app/Contents/MacOS/ImperatorIsland
  EXPECT: /minos 27\.2\s+sdk 27\.2/
  EVIDENCE: automatic-evidence=v1; definition-sha256=ef3cd2deb00ad41edd5fe2db526dc775f2fb13d4d87e819cba948b34608cffb5; exit=0; EXPECT=matched; output-sha256=0337f5ae755561fdb94f5839078c6389ba09d176112d6124fee6c40a4b01307e; output-bytes=18804; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G5: the store reader handles the cursor, dates, reused ids and one snapshot per read
  CHECK: swift test --filter NotificationDatabaseTests 2>&1
  EXPECT: Suite "Notification store reader" passed
  EVIDENCE: automatic-evidence=v1; definition-sha256=434f8ee89994f94e872f6920ce57b32fee7b4fe1424ecc4767c644666fd2ae28; exit=0; EXPECT=matched; output-sha256=7dcbcb66e63d91c044e26e21fafa32f38a4605f66f4d4ca0ab97fd83e0c4ef77; output-bytes=2906; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G6: the plist decoder accepts the shapes macOS writes
  CHECK: swift test --filter NotificationPayloadTests 2>&1
  EXPECT: Suite "Notification payload" passed
  EVIDENCE: automatic-evidence=v1; definition-sha256=a80e1a2b497f1c5e1bff948c2f86be026f4d3a023158995704d3f0f46e7f3b39; exit=0; EXPECT=matched; output-sha256=af632c4266bda53a877076ec077c2092a6f814259f4f2b63508e001f84f48703; output-bytes=1085; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G7: swipe directions survive natural scrolling and the menu bar swipe rule is shared
  CHECK: swift test --filter IslandSwipeTests 2>&1
  EXPECT: Suite "Island swipe" passed
  EVIDENCE: automatic-evidence=v1; definition-sha256=47150c7f32e1eb1d73891a29106af08ba1033f15eb7a522edd093f163f8f16dd; exit=0; EXPECT=matched; output-sha256=c6c86d4f518fa4915ee5417401ba045b7027bd97c9398fc5ea51fcccad301dbe; output-bytes=2056; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [ ] G8: a real notification reaches the island end to end
  EVIDENCE: pending

- [x] G9: the bundle is signed for the new bundle id with a certificate requirement that survives a rebuild
  CHECK: make bundle >/dev/null 2>&1 && codesign -d -r- build/ImperatorIsland.app 2>&1
  EXPECT: /identifier "com\.goranimperator\.ImperatorIsland"[\s\S]*certificate root = H"f394c3059a435c4f752407070287777ab3d9d654"/
  EVIDENCE: automatic-evidence=v1; definition-sha256=dbc47a11584ed651ee186e9b455c7554c874e75dbbe240f6f9f8aa9bab13b347; exit=0; EXPECT=matched; output-sha256=44e0fce37e52e44ffa524dfa414d445fe0ce608067e1241ec91b5b5bac7357a9; output-bytes=242; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G10: closing the history list never replays old entries and keeps live arrivals
  CHECK: swift test --filter IslandQueueHistoryTests 2>&1
  EXPECT: Suite "Island queue history" passed
  EVIDENCE: automatic-evidence=v1; definition-sha256=8148d7943bcffbff82dc200cdd56724af919cfbece2b86e3249bf1bc9a36e05e; exit=0; EXPECT=matched; output-sha256=f9e84484adab0b8d164e44b4a95ef80d6fa71766e188e789a9c37f72bebab8ce; output-bytes=2278; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G11: a reused record id replaces the stale entry and no list holds one id twice
  CHECK: swift test --filter IslandQueueIdentityTests 2>&1
  EXPECT: Suite "Island queue identity" passed
  EVIDENCE: automatic-evidence=v1; definition-sha256=78df7ace45d1c717d1fbe9780d08483abf12918657bd5ea90c72c2ddafdc9339; exit=0; EXPECT=matched; output-sha256=956b8db6b3f828deac291cdf6d106c89bb8c0899f3ff9f8b720291527f3b0d90; output-bytes=1369; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G12: deleting the notification rows is all or nothing
  CHECK: swift test --filter StoreClearingTests 2>&1
  EXPECT: Suite "Store clearing" passed
  EVIDENCE: automatic-evidence=v1; definition-sha256=fe233adc7a814955efbf33d5d3a93d04c31bfe467f9d8d78b163fde9035fb4d5; exit=0; EXPECT=matched; output-sha256=bd2423532b846296c99ae553639ad6aa942eb901f375d85c86b5f5f9c4aa1697; output-bytes=1041; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G13: Clear all runs off the main thread and always restarts the daemon it stopped
  CHECK: swift test --filter NotificationCenterResetTests 2>&1
  EXPECT: Suite "Notification Center reset" passed
  EVIDENCE: automatic-evidence=v1; definition-sha256=f976d954d8823fff1cde5767dacac1f97654a8b398dfc6cea48b741d3668d8b6; exit=0; EXPECT=matched; output-sha256=e80ab2f6ae1247c52a4d249d80981dac6aeb5aa15c1d8e8e12fac479d69b75e8; output-bytes=1214; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G14: the watcher opens one store snapshot per read and per reopen
  CHECK: ! grep -nE "database\.(maxRecordID|recordHealth|read|fetchPage)\(" Sources/ImperatorIslandApp/NotificationWatcher.swift && grep -c "withSnapshot" Sources/ImperatorIslandApp/NotificationWatcher.swift
  EXPECT: /^[1-9]\d*$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=3900c4d26d8cb573f2b82bb28b3143046021850bef94f847e6b97c1abbe53e1c; exit=0; EXPECT=matched; output-sha256=4355a46b19d348dc2f57c046f8ef63d4538ebb936000f3c9ee954a27460dd865; output-bytes=2; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G15: global pointer monitors run only while the island is on screen
  CHECK: swift test --filter MonitorScopeTests 2>&1
  EXPECT: Suite "Monitor scope" passed
  EVIDENCE: automatic-evidence=v1; definition-sha256=ea962823b78473c2ad154f582189f3d8abc64618bd446e9a3bceb7c70091926a; exit=0; EXPECT=matched; output-sha256=6f59826a26082c76209217ff4ef07480d36ebc33809269a1bc4e759e64406404; output-bytes=897; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G16: no event monitor spawns a task for every scroll or pointer event
  CHECK: ! grep -n -A8 -E "matching: \[?\.(scrollWheel|mouseMoved)" Sources/ImperatorIslandApp/*.swift | grep -E "Task[ ({]" && echo "no per-event task"
  EXPECT: no per-event task
  EVIDENCE: automatic-evidence=v1; definition-sha256=c42af1fc69404bca867f03256b9f366522918572b5d92d9ad39f8cdee3c0158d; exit=0; EXPECT=matched; output-sha256=b429e2b530c0de8caf12cf9bba9b6725289f5df00ce28e872f3b04ffd38c900a; output-bytes=18; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G17: each duplicated helper now exists once
  CHECK: test "$(grep -rh "struct LaunchAtLoginToggle" Sources | wc -l | tr -d ' ')" = 1 && ! grep -nE "(^|[^A-Za-z])Toggle\(" Sources/ImperatorIslandApp/MenuPanelView.swift && ! grep -rn 'subsystem: "' Sources && ! grep -rn "dy >= 12" Sources && test "$(grep -rh "ORDER BY r.rec_id DESC LIMIT 1" Sources | wc -l | tr -d ' ')" -le 1 && echo "one of each"
  EXPECT: one of each
  EVIDENCE: automatic-evidence=v1; definition-sha256=ff93fb612eb2cde77c2d26f379874688af4a17b1caab69a68c043d7a0f456f3f; exit=0; EXPECT=matched; output-sha256=cc4d1b757bfea08080f0db175d82ee46821d9af2a9136f786fc54bef4b0ea880; output-bytes=12; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G18: both scroll accumulators share one tested rule
  CHECK: swift test --filter ScrollGestureTests 2>&1
  EXPECT: Suite "Scroll gesture" passed
  EVIDENCE: automatic-evidence=v1; definition-sha256=c2bc6fdd8d0f899a608b770c5d8be2a3c2225f9b715159efb1f07a2573f59536; exit=0; EXPECT=matched; output-sha256=3f439fa4d2c1eff3f5d79881855733accbd1aafe81a33df188b8af52af8930b2; output-bytes=1465; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G19: both Clear all buttons call the same clear, and no alert stands in front of it
  CHECK: ! grep -rn "isConfirmingClearAll\|askToClearAll\|\.alert(" Sources/ImperatorIslandApp && grep -q "{ app.clearAll() }" Sources/ImperatorIslandApp/MenuPanelView.swift && grep -q "self?.clearAll()" Sources/ImperatorIslandApp/AppDelegate.swift && echo "direct clear"
  EXPECT: direct clear
  EVIDENCE: automatic-evidence=v1; definition-sha256=c880494b1d7108fc4ffec1324c8cf4bd24d97a75097aeba1835487b162f83019; exit=0; EXPECT=matched; output-sha256=b4de467fb9ffe77d1c5a304d64f64ecd404b557aac52f770bbcb94aaa574fe50; output-bytes=13; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G20: the Clear all button carries no brand red tint
  CHECK: ! grep -n "tint(AppColors.brand" Sources/ImperatorIslandApp/IslandView.swift && echo "neutral glass"
  EXPECT: neutral glass
  EVIDENCE: automatic-evidence=v1; definition-sha256=92786b065338ae0b935e78b496d666bb7c991122fe6d025622d09063e7d55e5c; exit=0; EXPECT=matched; output-sha256=2a362eacc36a70ce51665207be6ef04e76d8e02cf6708527608ef014984d0182; output-bytes=14; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G21: the bundle identity follows the Imperator naming
  CHECK: for key in CFBundleIdentifier CFBundleName CFBundleDisplayName NSHumanReadableCopyright; do /usr/libexec/PlistBuddy -c "Print :$key" Resources/Info.plist; done
  EXPECT: /^com\.goranimperator\.ImperatorIsland\nImperator Island\nImperator Island\nCopyright © 2026 Goran Imperator\. MIT License\.$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=c73387c630cf80f5d96cd0badcba4d6d77e245329afdee047bfbfeee8224778f; exit=0; EXPECT=matched; output-sha256=4cdf363f89a1d811e348b9e9380f1a1db197afb90d6f8e19b6ffa0e20e76d3eb; output-bytes=117; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G22: the old bundle id survives only in the one-time settings migration
  CHECK: ! grep -rn "com\.goran\.ImperatorIsland" Sources Resources Makefile README.md NOTES.md --exclude=DefaultsMigration.swift && grep -c "com.goran.ImperatorIsland" Sources/ImperatorIslandApp/DefaultsMigration.swift
  EXPECT: /^[1-9]\d*$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=bd3490f140acf63937e4aced881f3aba59d65b570e1237ed68fcd02f1f42a29c; exit=0; EXPECT=matched; output-sha256=53c234e5e8472b6ac51c1ae1cab3fe06fad053beb8ebfd8977b010655bfdd3c3; output-bytes=2; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G23: launch forces dark mode, the red accent and the process name, and starts the update check
  CHECK: grep -q "NSAppearance(named: .darkAqua)" Sources/ImperatorIslandApp/AppDelegate.swift && grep -q '"AppleAccentColor"' Sources/ImperatorIslandApp/AppDelegate.swift && grep -q '"processName"' Sources/ImperatorIslandApp/AppDelegate.swift && grep -q "UpdateChecker.shared.start()" Sources/ImperatorIslandApp/AppDelegate.swift && echo "launch branded"
  EXPECT: launch branded
  EVIDENCE: automatic-evidence=v1; definition-sha256=399c22d5a0428097b6a6305646f64d11a7436860926e8d332f2507dd5bb3569a; exit=0; EXPECT=matched; output-sha256=4eed4ec4f437545c55d6f0d209bd471bc150ac68bcdbefc2a8c6ab7b30f7281e; output-bytes=15; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G24: the menu has an About panel and Settings has the update rows
  CHECK: grep -q "AboutPanel.show()" Sources/ImperatorIslandApp/MenuPanelView.swift && grep -q "UpdateRows()" Sources/ImperatorIslandApp/SettingsView.swift && grep -q 'repoSlug = "goranimperator/imperator-island"' Sources/ImperatorIslandApp/UpdateChecker.swift && echo "about and updates"
  EXPECT: about and updates
  EVIDENCE: automatic-evidence=v1; definition-sha256=3d9aab9765a6e7e8e7c56d53175fcb34b405cc0e6cad5575bf4d7b558a6ea7f8; exit=0; EXPECT=matched; output-sha256=4f67ba1b7118c7f76c12a0d89b6e5d0df5e4e8597ea8aea8acf4234cfb6e3f38; output-bytes=18; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G25: release versions compare as numbers
  CHECK: swift test --filter ReleaseVersionTests 2>&1
  EXPECT: Suite "Release version" passed
  EVIDENCE: automatic-evidence=v1; definition-sha256=6d1c141022e59d4db7f2c352ca350d4451c8a0f2ea0c5547e1f58935b78e4818; exit=0; EXPECT=matched; output-sha256=b4432626ac8471ca0ecd57119788ff58e6a2f37f820c0f53928bde008248472c; output-bytes=1000; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G26: the badge is the brandbook dot and the glyph stays a template
  CHECK: swift test --filter IconTests 2>&1
  EXPECT: Suite "Menu bar icon" passed
  EVIDENCE: automatic-evidence=v1; definition-sha256=b890b2bea8d305eaf46a7848b01358ae08fb5a446b1dd9634054fb229df70d6c; exit=0; EXPECT=matched; output-sha256=ca7774bbfca985ce2cc8b895179d2ef4ac86bc1f0fe17f4d09c31741a83d3b0c; output-bytes=895; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G27: the status item is square
  CHECK: grep -c "NSStatusItem.squareLength" Sources/ImperatorIslandApp/StatusItemController.swift
  EXPECT: /^[1-9]\d*$/m
  EVIDENCE: automatic-evidence=v1; definition-sha256=2a275232372a3b98f4a41f0e1a33330d3e02e8aadaabe653c827e4b50351735d; exit=0; EXPECT=matched; output-sha256=4355a46b19d348dc2f57c046f8ef63d4538ebb936000f3c9ee954a27460dd865; output-bytes=2; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G28: the repo carries the release files the imperator-release skill requires
  CHECK: grep -q "^MIT License" LICENSE && grep -q "Copyright (c) 2026 Goran Imperator" LICENSE && test -f CLAUDE.md && make -n dist VERSION=1.2.3 >/dev/null && make -n release VERSION=1.2.3 >/dev/null && make check-version VERSION=1.2.3 >/dev/null && ! make check-version >/dev/null 2>&1 && git check-ignore -q dist/x && git check-ignore -q .claude/settings.local.json && echo "release files"
  EXPECT: release files
  EVIDENCE: automatic-evidence=v1; definition-sha256=f4cc1227b1773531fe0e433e3856df8e2771342b1d38611684b4a704f9cef484; exit=0; EXPECT=matched; output-sha256=591737a35bf5eadee87e9ea3c9f79fd125d6e3d847c19946b9725a1bf66c57f3; output-bytes=14; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G29: the README states current facts and has the release skill sections
  CHECK: ! grep -nE "half a second at a time|both are probed|ad-hoc signed bundle can drop|82 tests|85 tests" README.md && for s in Install Permissions Use Build Release Layout License; do grep -q "^## $s" README.md || exit 1; done && echo "readme current"
  EXPECT: readme current
  EVIDENCE: automatic-evidence=v1; definition-sha256=09501c86484df42a26c2effe665871f444c5d6d0ba3da0805acba41d55d8973a; exit=0; EXPECT=matched; output-sha256=fd6e2486fe941e2e987695a0510b1d8ffdc86ea9046629228ca734a8f5bbd5b5; output-bytes=15; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G30: no text file holds an em dash, an en dash or an HTML comment
  CHECK: git ls-files -co --exclude-standard -- '*.swift' '*.md' '*.plist' Makefile LICENSE .gitignore | xargs perl -CSD -ne 'if (/[\x{2013}\x{2014}]|<\x{21}--/) { print "$ARGV:$.\n"; $bad = 1 } close ARGV if eof; END { exit($bad ? 1 : 0) }' && echo "clean text"
  EXPECT: clean text
  EVIDENCE: automatic-evidence=v1; definition-sha256=fd181752fcc37f7ba003f35a04eb3a3f71afdc5242b34a7cff6298ae3100a6f3; exit=0; EXPECT=matched; output-sha256=573e858c51ff2fae8642a63289d7cfc2cae3237a109e8330390531e9b7156e88; output-bytes=11; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [x] G31: the release build is universal
  CHECK: make dist VERSION=0.0.0 >/dev/null 2>&1 && lipo -archs build/ImperatorIsland.app/Contents/MacOS/ImperatorIsland
  EXPECT: /x86_64 arm64|arm64 x86_64/
  EVIDENCE: automatic-evidence=v1; definition-sha256=227825f976ef7bd96a45ac035a2d09f6385066f6eefcd3931aa8596b7fe93b39; exit=0; EXPECT=matched; output-sha256=9cb483fd3739db2602d4c5bf672f4af954dc6dad82b36e8642b034af58f11c11; output-bytes=13; shell=/bin/sh; cwd=/Users/goran/Code/imperator/imperator-island; path=dc3bf09959ca/33 entries

- [ ] G32: an independent multi-agent review of the fixed code finds nothing left unfixed
  EVIDENCE: pending

- [ ] G33: a second /code-review finds nothing left unfixed
  EVIDENCE: pending
