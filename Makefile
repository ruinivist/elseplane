.PHONY: build deploy fmt preview run run-release workers debug-start debug-status debug-reload debug-restart debug-stop test test-vm test-web test-js test-tools test-lints

GIT_SHA ?= $(shell git rev-parse HEAD)
GITHUB_MEDIATOR_URL ?=
GITHUB_APP_SLUG ?=
GITHUB_SAME_ORIGIN ?= false

# overwrites some of these vars so other checkouts don't need to get the whole mediator setup unless needed
-include local-mediator/run.mk

WEB_LAUNCH_URL ?= http://localhost:3000
RUN_GITHUB_MEDIATOR_URL ?= $(GITHUB_MEDIATOR_URL)
RUN_GITHUB_APP_SLUG ?= $(GITHUB_APP_SLUG)
FLUTTER_RUN_ARGS ?=
VM_TEST_ARGS ?=
WORKER_SERVICES := lib/canvas/search/canvas_search_service
export TASK

fmt:
	dart format lib test tool/theme_lints/lib tool/theme_lints/test

test: test-vm test-web test-js

# Select browser tests before compilation. Everything else runs on the VM.
test-vm test-web:
	@set -e; \
	files=$$(grep -r $(if $(filter test-web,$@),-l,-L) --include='*_test.dart' "^@TestOn('browser')" test); \
	test -n "$$files"; \
	flutter test $(if $(filter test-web,$@),--platform chrome,$(VM_TEST_ARGS)) $$files

# Checks the inline scripts in web/index.html, which Dart tests do not load.
test-js:
	node --test test/web/index_html_test.cjs

# Covers the elseplane-debug scripts, not the app, so `make test` leaves it out.
test-tools:
	python3 -m unittest discover -s .agents/skills/elseplane-debug/scripts

# Checks the theme rules in tool/theme_lints, then the app with them.
test-lints:
	cd tool/theme_lints && dart pub get && dart analyze && dart test
	flutter analyze

workers:
	dart run build_runner build
	mkdir -p web/workers
	set -e; for service in $(WORKER_SERVICES); do \
		entry=$$service.web.g.dart; \
		output=web/workers/$${entry##*/}; \
		dart compile js -O2 --no-source-maps "$$entry" -o "$$output.js"; \
		dart compile wasm --no-source-maps "$$entry" -o "$$output.wasm"; \
		rm -f "$$output.js.deps" "$$output.js.map" "$$output.wasm.map"; \
	done

run: workers
	flutter run -d chrome --web-hostname=127.0.0.1 --web-port=3000 --web-launch-url=$(WEB_LAUNCH_URL) --dart-define=GIT_SHA=$(GIT_SHA) --dart-define=GITHUB_MEDIATOR_URL=$(RUN_GITHUB_MEDIATOR_URL) --dart-define=GITHUB_APP_SLUG=$(RUN_GITHUB_APP_SLUG) $(FLUTTER_RUN_ARGS)

run-release: workers
	flutter run --release -d chrome --web-hostname=127.0.0.1 --web-port=3000 --web-launch-url=$(WEB_LAUNCH_URL) --dart-define=GIT_SHA=$(GIT_SHA) --dart-define=GITHUB_MEDIATOR_URL=$(RUN_GITHUB_MEDIATOR_URL) --dart-define=GITHUB_APP_SLUG=$(RUN_GITHUB_APP_SLUG)

debug-start:
	@python3 .agents/skills/elseplane-debug/scripts/debug.py start

debug-status:
	@python3 .agents/skills/elseplane-debug/scripts/debug.py status

debug-reload:
	@python3 .agents/skills/elseplane-debug/scripts/debug.py reload

debug-restart:
	@python3 .agents/skills/elseplane-debug/scripts/debug.py restart

debug-stop:
	@python3 .agents/skills/elseplane-debug/scripts/debug.py stop

preview:
	flutter widget-preview start

build: workers
	flutter build web --wasm --dart-define=GIT_SHA=$(GIT_SHA) --dart-define=GITHUB_MEDIATOR_URL=$(GITHUB_MEDIATOR_URL) --dart-define=GITHUB_APP_SLUG=$(GITHUB_APP_SLUG) --dart-define=GITHUB_SAME_ORIGIN=$(GITHUB_SAME_ORIGIN)

deploy: build
	wrangler deploy
