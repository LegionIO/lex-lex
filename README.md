# lex-lex

The extension registry for [LegionIO](https://github.com/LegionIO). It keeps
extension, runner and function IDs in the shared Data catalog so the task engine
can resolve a method by runner namespace and function name.

## Setup

Install `lex-lex` in the host bundle. It requires Ruby 3.4 or later and
`legion-data` 1.6.11 or later with shared migrations applied. The extension
requires a connected Data service. Migrations seed a few built-in records.
Registration supplies the functions for the loaded extensions.

## Registration

With LegionIO 1.9.65, a node with connected Data and an active registry runs
`Legion::Extensions::Lex::Runners::Register.save` through the local job engine
at startup. The same process refreshes its static catalog cache. Nodes without
a local registry publish `LexRegister` with the routing key
`extension_manager.register.save` for a `lex.register` subscriber. Both paths
avoid creating a task or triggering child jobs.

The `opts:` argument accepts a runner hash or an array of runner hashes.
A running host can also register a component directly.

```ruby
registration = Legion::Extensions::Lex::Runners::Register
result = registration.save(opts: Legion::Extensions::Lex.runners)
result.fetch(:extension_id) if result[:success]
```

A single extension returns `success`, `extension_id`, `runners` and `functions`.
A batch of multiple extensions returns `extensions` in place of `extension_id`.
Empty components are skipped. Invalid batches fail before writing. Database
errors roll back the delivery and propagate to the job engine.

Repeated deliveries preserve IDs, custom queues and routes, disabled rows and
local-only policies. A generated runner stores its route prefix, for example
`lex.service.inner.runners.work`. Dispatchers append the function name.
The exchange and the routing prefix are independent. For example, a runner
can use `lex.service.inner.runners.work` on the shared `task` exchange.
Literal subscriptions can have their own transport bindings.

An active function can recover a stale non-remote registration when the loaded
host explicitly admits that same method and its exact stored subscription route
and exchange. A remote descriptor alone cannot restore availability. Disabled
extension, runner and function rows, current local-only policies and custom
destinations remain unchanged.


An older producer can send raw builder descriptors with `settings_path` and
no routing metadata. For a new entry this keeps the original extension-name
exchange and the `extension.runner.function` key used by Dynamic. A replay
keeps any route already registered by a newer host.

Earlier hosts use the one-shot sync actor. To reconcile active components
explicitly, call `Legion::Extensions::Lex::Runners::Sync.sync`. It returns
`success`, `synced`, `created` and `updated` for the extension rows. This operation
does not create relationships or schedules.

## Settings

| Setting under `extensions.lex` | Default | Purpose |
| --- | ---: | --- |
| `registration_batch_size` | 250 | Maximum rows per insert or update statement, a positive integer |
| `sync_delay_seconds` | 5 | Startup delay for the fallback sync |
| `agent_watch_interval_seconds` | 30 | Interval between YAML agent checks |

## Runners

| Runner | Methods |
| --- | --- |
| Extension | create, update, get, delete |
| Runner | create, update, get, delete |
| Function | create, update, get, delete, build_args |
| Register | save |
| Sync | sync |

## Development

```bash
bundle install
mkdir -p tmp
bundle exec rspec --format json --out tmp/rspec_results.json --format progress --out tmp/rspec_progress.txt
bundle exec rubocop
```

The tests use the Data models and an in-memory SQLite database.

## License

MIT
