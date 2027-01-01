XCODEPROJ = macos/ClaudeUsageBar.xcodeproj
SCHEME    = ClaudeUsageBar
APP_NAME  = Claude Usage Bar

# Resolve DerivedData build path
BUILD_DIR = $(shell xcodebuild -project $(XCODEPROJ) -scheme $(SCHEME) \
              -configuration Debug -showBuildSettings 2>/dev/null \
              | grep -m1 'BUILT_PRODUCTS_DIR' | awk '{print $$3}')

.PHONY: build run clean generate check-dashboard

generate:
	cd macos && xcodegen generate

SWIFTC ?= swiftc
DASHBOARD_SRC = macos/Sources/ClaudeUsageBar

check-dashboard:
	mkdir -p macos/.build
	$(SWIFTC) -swift-version 6 -parse-as-library \
		$(DASHBOARD_SRC)/UsageHistoryModel.swift $(DASHBOARD_SRC)/UsageHistory.swift \
		$(DASHBOARD_SRC)/UsageModel.swift $(DASHBOARD_SRC)/PaceCoachService.swift \
		$(DASHBOARD_SRC)/SessionPace.swift \
		scripts/check-dashboard.swift -o macos/.build/check-dashboard
	macos/.build/check-dashboard

build:
	xcodebuild -project $(XCODEPROJ) -scheme $(SCHEME) -configuration Debug build -quiet

run: build
	@pkill -f "$(APP_NAME)" 2>/dev/null || true
	@open "$(BUILD_DIR)/$(APP_NAME).app"

clean:
	xcodebuild -project $(XCODEPROJ) -scheme $(SCHEME) clean -quiet
	rm -rf ~/Library/Developer/Xcode/DerivedData/ClaudeUsageBar-*
