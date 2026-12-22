# Running checks in a fork worktree

`script/sandbox/run` runs a command in a Ruby container with Postgres and Redis
of its own for the git worktree in the current directory. Nothing is published
on the host, so any number of worktrees can run at the same time. Only Docker is
needed; Flutter comes from the flake.

Before the command it installs missing gems, loads the test database when it is
new or `db/schema.rb` changed, and builds Tailwind when the build is missing.
The exit code is that of the command.

Run everything from the root of the worktree. A worktree whose branch does not
have the script can call the one of another worktree by its absolute path; the
current directory decides which worktree is used.

## Rails

```sh
# One file
script/sandbox/run bin/rails test test/models/account_test.rb

# One test, by line or by name
script/sandbox/run bin/rails test test/models/account_test.rb:42
script/sandbox/run bin/rails test test/models/account_test.rb -n /destroy/

# Full suite
script/sandbox/run bin/rails test

# System tests, in a Chromium container
script/sandbox/run --browser env DISABLE_PARALLELIZATION=true bin/rails test test/system/property_test.rb

# Shell
script/sandbox/run bash
```

The encryption tests skip themselves without keys. CI runs them separately:

```sh
script/sandbox/run env ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY=test ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY=test ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT=test bin/rails test $(grep -rl --include='*_test.rb' 'encryption_ready?' test)
```

## Lint and security

```sh
script/sandbox/run bin/rubocop
script/sandbox/run bundle exec erb_lint --lint-all
script/sandbox/run bin/brakeman --no-pager
script/sandbox/run bash -c 'npm ci && npm run lint'
```

`erb_lint ./app/**/*.erb` checks only two files when bash expands the pattern;
`--lint-all` checks all of them.

## API

```sh
# Regenerates docs/api/openapi.yaml
script/sandbox/run bash -c 'RAILS_ENV=test bundle exec rake rswag:specs:swaggerize'

# Runs the documented requests, as CI does
script/sandbox/run bundle exec rspec

# Consistency check; --compliance also lists violations in the current API
script/sandbox/run bundle exec ruby test/support/verify_api_endpoint_consistency.rb
```

## Flutter

```sh
nix develop --command bash -c 'cd mobile && flutter pub get'
nix develop --command bash -c 'cd mobile && flutter analyze --no-fatal-infos'
nix develop --command bash -c 'cd mobile && flutter test'
```

`flutter pub get` may reformat a generated file. Do not commit that:

```sh
git restore mobile/lib/l10n/app_localizations.dart
```

## Cleanup

```sh
# Containers, network and database of this worktree; run it before `git worktree remove`
script/sandbox/run --down
```

The database lives in memory, so it is also gone after a reboot and gets loaded
again on the next run. If the worktree is already gone, find its project with
`docker compose ls --all` and run `docker compose --project-name <project> down`.

The image `sure-sandbox:<toolchain>` and the gems in
`~/.cache/sure-sandbox/<toolchain>` are shared by all worktrees and stay. A new
Ruby version or a changed `.devcontainer/Dockerfile` creates a new pair.

## Things to know

- Run one test command at a time per worktree. Two would share the same test
  databases. Linters can run next to it.
- A run killed with SIGKILL leaves its container running. `--down` removes it.
- `npm ci` writes `node_modules` for Linux into the worktree (ignored by git).

## Duration and parallelism

Measured on an Apple Silicon machine with 10 cores and 62 GB RAM (Asahi, 16K
pages), while another agent was running tests as well.

| Run | Duration |
| --- | --- |
| Building the image, once per toolchain | 1:36 |
| First run after that (gems, database, Tailwind, one file) | 0:56 |
| First run in another worktree, image and gems there | about 0:25 |
| One test file afterwards | 0:07 to 0:09 |
| Full suite, 10 workers | 4:14 to 5:26 |
| Two full suites at once, 5 workers each | 11:04 and 11:17 |
| Two full suites at once, 3 workers each | 9:19 and 9:34 |

`PARALLEL_WORKERS` defaults to 3, so that four worktrees together start 12
workers on 10 cores. Two suites with 5 workers were slower than with 3, though the
other agent added a varying load to both. When no other worktree is testing, use
all cores:

```sh
PARALLEL_WORKERS=10 script/sandbox/run bin/rails test
```

A full suite takes about 3 GB (3 workers) to 4 GB (5 workers) of memory plus
1 GB for Postgres.

## 16K memory pages

Everything here runs on 16K pages: Postgres 16 with pgvector, `redis:latest`
(its bundled jemalloc included), Ruby 3.4.13 (built without jemalloc), Selenium
with Chromium, and the precompiled gems and tools (nokogiri, ffi,
google-protobuf, tailwindcss, Biome).
