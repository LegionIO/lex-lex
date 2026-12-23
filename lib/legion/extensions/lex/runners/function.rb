# frozen_string_literal: true

module Legion
  module Extensions
    module Lex
      module Runners
        module Function
          include Legion::Extensions::Helpers::Lex

          RESERVED_ARG_NAMES = %w[opts options * ** &].freeze

          def create(runner_id:, name:, active: true, **opts)
            existing = Legion::Data::Model::Function.where(runner_id: runner_id, name: name.to_s).first
            return update(function_id: existing.id, active: active, **opts) if existing # rubocop:disable Legion/Extension/RunnerReturnHash

            insert = { runner_id: runner_id, name: name.to_s, active: active }
            insert[:args] = json_dump(opts[:formatted_args]) if opts.key?(:formatted_args)
            id = Legion::Data::Model::Function.insert(insert)
            Legion::Data.reload_static_cache
            { success: true, function_id: id }
          end

          def update(function_id:, **opts)
            rows = Legion::Data::Model::Function.where(id: function_id)
            function = rows.first
            return { success: false, reason: 'function not found' } unless function

            changes = opts.slice(:active)
            changes[:args] = json_dump(opts[:formatted_args]) if opts.key?(:formatted_args)
            changes.reject! { |key, value| function.values[key] == value }
            return { success: true, changed: false, function_id: function_id } if changes.empty?

            rows.update(changes)
            Legion::Data.reload_static_cache
            { success: true, changed: true, updates: changes, function_id: function_id }
          end

          def get(function_id:, **)
            record = Legion::Data::Model::Function.where(id: function_id).first
            return { success: false, reason: 'not found' } unless record

            { success: true, values: record.values }
          end

          def delete(function_id:, **)
            return { success: false, reason: 'not found' } if Legion::Data::Model::Function.where(id: function_id).delete.zero?

            Legion::Data.reload_static_cache
            { success: true, function_id: function_id }
          end

          def build_args(raw_args:, **)
            args = {}
            raw_args.each do |kind, name|
              next if %w[rest keyrest block].include?(kind.to_s)

              args[name] = kind unless name.nil? || RESERVED_ARG_NAMES.include?(name.to_s)
            end
            { success: true, formatted_args: args }
          end
        end
      end
    end
  end
end
