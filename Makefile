.PHONY: build release test clean bundle dist icon install run cert hook-test probe

APP_DEST := $(HOME)/Applications/Cubi.app
IDENTITY ?= $(or $(CUBI_SIGN_IDENTITY),cubi-dev)

build:
	swift build

release:
	swift build -c release

# Command Line Tools ship swift-testing outside the default search paths; Xcode does not need these.
CLT_FW  := /Library/Developer/CommandLineTools/Library/Developer/Frameworks
CLT_LIB := /Library/Developer/CommandLineTools/Library/Developer/usr/lib
TEST_FLAGS := -Xswiftc -F$(CLT_FW) -Xlinker -F$(CLT_FW) -Xlinker -rpath -Xlinker $(CLT_FW) -Xlinker -rpath -Xlinker $(CLT_LIB)

test:
	swift test $(TEST_FLAGS)

# The build --probe-present and --probe-companion run from: Packaging/probe-Info.plist embedded (its own bundle id and
# LSUIElement), so it neither shares Cubi's settings nor checks in as an ordinary app that takes
# focus. Its own scratch path: the .build that bundle and install use never gets the section.
probe:
	swift build --scratch-path build/probe --product cubi -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker Packaging/probe-Info.plist
	@echo "probe build: build/probe/debug/cubi"

clean:
	rm -rf .build build

# Checks for the self-signed Code Signing certificate used by scripts/bundle.sh.
cert:
	@if security find-identity -p codesigning | grep -q '"$(IDENTITY)"'; then \
	  echo "identity '$(IDENTITY)' found"; \
	else \
	  echo "identity '$(IDENTITY)' not found. Create it once:"; \
	  echo "  Keychain Access → menu Keychain Access → Certificate Assistant → Create a Certificate…"; \
	  echo "  Name: $(IDENTITY)   Identity Type: Self Signed Root   Certificate Type: Code Signing"; \
	  exit 1; \
	fi

# Render the app icon from the app itself (no image assets in the repo).
icon: release
	mkdir -p build
	.build/release/cubi --render-icon build/cubi-icon.png
	scripts/make-icns.sh build/cubi-icon.png build/cubi.icns

bundle:
	CUBI_SIGN_IDENTITY=$(IDENTITY) scripts/bundle.sh

# Release artefacts with fixed names: install.sh fetches releases/latest/download/Cubi.zip.
dist: bundle
	cd build && ditto -c -k --keepParent Cubi.app Cubi.zip && shasum -a 256 Cubi.zip > Cubi.zip.sha256
	@echo "wrote build/Cubi.zip and build/Cubi.zip.sha256"

install: bundle
	mkdir -p $(HOME)/Applications
	rsync -a --delete build/Cubi.app/ "$(APP_DEST)/"
	# 「重開 Cubi」: a fresh process even while Cubi runs (Finder only re-activates it); a stuck copy is replaced.
	osacompile -o "$(HOME)/Applications/重開 Cubi.app" -e 'do shell script "open -n " & quoted form of "$(APP_DEST)"'
	@echo "installed $(APP_DEST)"

run: install
	-pkill -x cubi
	sleep 1
	open "$(APP_DEST)"

# Feed a fake payload through the relay with the app absent: must exit 0 and print nothing.
hook-test: release
	echo '{"hook_event_name":"SessionStart","session_id":"test"}' | .build/release/cubi-hook --agent claude-code --event SessionStart; echo "exit=$$?"
