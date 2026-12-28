# Changelog

## [0.3.8] - 2026-12-28

### Fixed
- Restore an active function's derived remote availability when the loaded host admits its exact subscription again. Require matching local function policy, routing key and exchange; remote descriptors alone cannot clear a previous denial.
- Preserve disabled catalog rows, current local-only declarations and custom destinations during reconciliation. Keep existing function and relationship identities.
- Compile SQLite against prerelease MRI instead of loading a prebuilt extension with a different Ruby ABI.

## [0.3.7] - 2026-12-23

### Fixed
- Accept both a single runner hash and batches from `LexRegister`. Preserve the single-extension result and reject malformed batches before writing.
- Register loaded nested components with their owning namespaces, generated routing prefixes and local-only function policies. Preserve existing IDs, disabled records and custom routes.
- Consume catalog messages without creating parentless subtasks. Use the one-shot sync only on older hosts without native boot registration.
- Respect the declared exchange independently of a runner's routing prefix, including native routes bound to shared exchanges.
- Preserve name-based Dynamic delivery for legacy descriptors without route metadata. Replaying them leaves existing explicit routes intact.
- Read current rows through Data models and refresh static caches after registration so stale or frozen cache entries cannot break writes.
- Exclude forwarding arguments such as `**metadata` from CLI prompts.

### Changed
- Batch inserts and changes in one transaction per delivery. Cancel and roll back an interrupted registration between batches.
- Configure the registration batch size, startup sync delay and YAML watcher interval under `extensions.lex`.
- Require `legion-data` 1.6.11 or later for function visibility, runner uniqueness and routing keys.

## [0.3.6] - 2026-05-27

### Changed
- Use Sequel static_cache for Extension/Runner/Function lookups in Register#save, eliminating per-message PG round-trips for existing records
- Fall back to `.where` queries when static_cache plugin is not loaded (test environments)
- Reload static caches after inserts/updates to keep in-memory state fresh

## [0.3.5] - 2026-03-30

### Changed
- update to rubocop-legion 0.1.7, resolve all offenses

## [0.3.4] - 2026-03-29

### Fixed
- Add transport layer with queue bound to Extensions exchange (routing key `extension_manager.register.#`), fixing LexRegister messages being published but never consumed

## [0.3.3] - 2026-03-22

### Changed
- Add runtime dependencies to gemspec: legion-cache, legion-crypt, legion-data, legion-json, legion-logging, legion-settings, legion-transport
- Replace hand-rolled stubs in spec_helper with real sub-gem requires (legion-logging, legion-json, legion-settings)

## [0.3.2] - 2026-03-20

### Fixed
- `Actor::AgentWatcher` now overrides `runner_class` to return `self.class`, preventing the framework from attempting to resolve the non-existent `Runners::AgentWatcher` constant

## [0.3.1] - 2026-03-20

### Added
- `Actor::AgentWatcher` — interval actor (every 30s) that detects file modifications to loaded YAML agent definitions and triggers hot-reload via `Legion::Extensions.load_yaml_agents`
- Conditional require of `AgentWatcher` in entry point (only when `Legion::Extensions::Actors::Every` is available)

## [0.3.0] - 2026-03-18

### Fixed
- `data_required?` now correctly overrides Core default (was instance method, framework ignored it)
- Sync runner only increments update counter on actual DB writes
- Sync runner no longer re-enables intentionally disabled extensions
- Register.save guards against nil extension_id after creation failure

### Changed
- Renamed shadowed `update` local variables to `changes` in Extension, Runner, Function modules

## [0.2.1] - 2026-03-17

### Fixed
- Remove debug `false` return in Sync actor `enabled?` that prevented sync from ever running

## [0.2.0] - 2026-03-14

### Added
- Sync runner: reconciles in-memory extensions with database on startup
- Sync Once actor: fires 5s after startup, guarded by `Legion::Data.connected?`
- Nil guards on all CRUD operations (return `{ success: false }` instead of raising)
- Comprehensive spec suite (55 specs)

### Changed
- Modernized to Ruby >= 3.4
- Register.save uses direct module calls instead of `Legion::Runner.run` chain
- Register.save is now an instance method (was `self.save`)
- Updated gemspec: GitHub URLs, rubygems_mfa_required, modern dev dependencies
- Updated rubocop config to match current LegionIO conventions
- All runners guard `include Legion::Extensions::Helpers::Lex` with `defined?` check

### Removed
- Bitbucket pipeline config
- Docker deployment script
- Old Dockerfile

## [0.1.3] - Legacy

- Original Bitbucket-era release
- Ruby 2.5 minimum
- Extension/Runner/Function CRUD via `Legion::Runner.run` chain
