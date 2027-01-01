# The speech tests assert wall-clock deadlines (a 0.3 s timer must fire inside 2 s). ClickyCoreTests has hundreds of
# tests that block pool threads on child processes and pipes, so in one process the timer's continuation waits behind
# them for 2 to 4 s. Two runs, speech second and alone, keep the deadlines honest without loosening them. Both always
# run; the target fails when either does.
# scripts/test-times.py turns each run's event stream into one `test-gate-time:` line per test file.
# The streams are emptied first, so a run that dies early never prints an older run's times.
test:
	@status=0; build="$(CURDIR)/Packages/ClickyCore/.build"; \
	mkdir -p "$$build"; : > "$$build/events-core.jsonl"; : > "$$build/events-speech.jsonl"; \
	swift test --package-path Packages/ClickyCore --skip ClickySpeechTests --event-stream-output-path "$$build/events-core.jsonl" || status=1; \
	swift test --package-path Packages/ClickyCore --filter ClickySpeechTests --event-stream-output-path "$$build/events-speech.jsonl" || status=1; \
	python3 -I scripts/test-times.py "$$build/events-core.jsonl" "$$build/events-speech.jsonl"; \
	exit $$status

build:
	bash scripts/build-app.sh

.PHONY: test build
