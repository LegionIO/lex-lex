# frozen_string_literal: true

module Legion
  module Extensions
    module Lex
      module Runners
        module Runner # rubocop:disable Legion/Extension/RunnerPluralModule
          include Legion::Extensions::Helpers::Lex

          def create(extension_id:, name:, active: true, **opts)
            existing = Legion::Data::Model::Runner.where(extension_id: extension_id, name: name.to_s).first
            return update(runner_id: existing.id, name: name.to_s, active: active, **opts) if existing # rubocop:disable Legion/Extension/RunnerReturnHash

            id = Legion::Data::Model::Runner.insert(
              extension_id: extension_id, name: name.to_s, active: active, namespace: opts.fetch(:namespace, ''),
              queue: opts.fetch(:queue, name.to_s), uri: opts.fetch(:uri, name.to_s), routing_key: opts[:routing_key]
            )
            Legion::Data.reload_static_cache
            { success: true, runner_id: id }
          end

          def update(runner_id:, **opts)
            rows = Legion::Data::Model::Runner.where(id: runner_id)
            runner = rows.first
            return { success: false, reason: 'runner not found' } unless runner

            changes = opts.slice(:name, :namespace, :active, :queue, :uri, :routing_key).reject { |key, value| runner.values[key] == value }
            return { success: true, changed: false, runner_id: runner_id } if changes.empty?

            rows.update(changes)
            Legion::Data.reload_static_cache
            { success: true, changed: true, updates: changes, runner_id: runner_id }
          end

          def get(runner_id:, **)
            record = Legion::Data::Model::Runner.where(id: runner_id).first
            return { success: false, reason: 'not found' } unless record

            { success: true, values: record.values }
          end

          def delete(runner_id:, **)
            return { success: false, reason: 'not found' } if Legion::Data::Model::Runner.where(id: runner_id).delete.zero?

            Legion::Data.reload_static_cache
            { success: true, runner_id: runner_id }
          end
        end
      end
    end
  end
end
