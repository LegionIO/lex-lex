# frozen_string_literal: true

module Legion
  module Extensions
    module Lex
      module Runners
        module Extension
          include Legion::Extensions::Helpers::Lex

          def create(name:, namespace:, active: true, **opts)
            existing = Legion::Data::Model::Extension.where(name: name.to_s).first
            return update(extension_id: existing.id, namespace: namespace, active: active, **opts) if existing # rubocop:disable Legion/Extension/RunnerReturnHash

            id = Legion::Data::Model::Extension.insert(name: name.to_s, namespace: namespace, active: active,
                                                       exchange: opts.fetch(:exchange, name.to_s), uri: opts.fetch(:uri, name.to_s))
            Legion::Data.reload_static_cache
            { success: true, extension_id: id }
          end

          def update(extension_id:, **opts)
            rows = Legion::Data::Model::Extension.where(id: extension_id)
            extension = rows.first
            return { success: false, reason: 'extension not found' } unless extension

            changes = opts.slice(:name, :namespace, :active, :exchange, :uri).reject { |key, value| extension.values[key] == value }
            return { success: true, changed: false, extension_id: extension_id } if changes.empty?

            rows.update(changes)
            Legion::Data.reload_static_cache
            { success: true, changed: true, updates: changes, extension_id: extension_id }
          end

          def get(extension_id: nil, name: nil, namespace: nil, **)
            filters = { id: extension_id, name: name, namespace: namespace }.compact
            record = Legion::Data::Model::Extension.where(filters).first
            return { success: false, reason: 'not found' } unless record

            { success: true, values: record.values }
          end

          def delete(extension_id:, **)
            return { success: false, reason: 'not found' } if Legion::Data::Model::Extension.where(id: extension_id).delete.zero?

            Legion::Data.reload_static_cache
            { success: true, extension_id: extension_id }
          end
        end
      end
    end
  end
end
