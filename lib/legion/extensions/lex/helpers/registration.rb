# frozen_string_literal: true

module Legion
  module Extensions
    module Lex
      module Helpers
        # One instance per delivery. Model[id] and Model.all can return frozen
        # rows cached before another process or an extension migration ran.
        class Registration
          include Legion::Extensions::Helpers::Lex

          def self.loaded_components(**)
            entries = Legion::Extensions.find_extensions
            return Legion::Extensions.loaded_extension_modules unless entries.any? { |entry| entry.key?(:tool_components) }

            entries.flat_map do |entry|
              next [] unless Legion::Extensions.extension_handle(entry[:gem_name])&.dispatchable?

              Array(entry[:tool_components])
            end.uniq
          end

          def initialize(components:, **)
            @components = components.to_h { |component| [component.name, component] }
            @batch_size = settings.fetch(:registration_batch_size)
            raise ArgumentError, 'registration_batch_size must be a positive integer' unless @batch_size.is_a?(Integer) && @batch_size.positive?
          end

          def save(extensions:, **)
            # Claim SQLite's writer before reading. Other writers can win a
            # unique-key race on shared databases, so retry with a fresh snapshot.
            database = Legion::Data::Model::Extension.db
            options = database.database_type == :sqlite ? { mode: :immediate } : {}
            counts = database.transaction(savepoint: true, retry_on: Sequel::UniqueConstraintViolation, **options) do
              check_dispatch
              @counts = { extensions: extensions.size }
              register_extensions(extensions: extensions)
              register_runners(extensions: extensions)
              register_functions(extensions: extensions)
              check_dispatch
              @counts
            end
            Legion::Data.reload_static_cache if counts
            counts
          end

          private

          def register_extensions(extensions:)
            model = Legion::Data::Model::Extension
            dataset = model.where(name: extensions.map { |entry| entry.fetch(:name) }).naked
            previous = dataset.to_hash(:name)
            rows = extensions.to_h do |entry|
              name = entry.fetch(:name)
              namespace = entry.fetch(:namespace)
              exchange = exchange_name(previous: previous[name], name: name, namespace: namespace, runners: entry.fetch(:runners))
              [name, { name: name, namespace: namespace, exchange: exchange }]
            end
            created, updated = write(model: model, previous: previous, rows: rows) { |row| row.merge(uri: row[:name]) }
            @counts[:created] = created
            @counts[:updated] = updated
            @extensions = created.positive? ? dataset.to_hash(:name) : previous.merge(rows) { |_, old, row| old.merge(row) }
            @counts[:extension_id] = @extensions.fetch(extensions.first.fetch(:name)).fetch(:id)
          end

          def exchange_name(previous:, name:, namespace:, runners:)
            info = runners.values.first
            existing = previous&.dig(:exchange)
            # Raw builder descriptors predate route metadata. Their Dynamic
            # callers address extension.runner.function on the name exchange.
            return existing.to_s.empty? ? name : existing unless info.key?(:routing_key) || info.key?(:exchange)

            prefix = registration_prefix(namespace: namespace, info: info)
            return existing unless [nil, '', name, prefix].include?(existing)

            info[:exchange] || prefix || name
          end

          def registration_prefix(namespace:, info:)
            return @components[namespace]&.amqp_prefix unless info[:settings_path]

            Legion::Extensions::Helpers::Segments.segments_to_amqp_prefix(info[:settings_path])
          end

          def register_runners(extensions:)
            model = Legion::Data::Model::Runner
            dataset = model.where(extension_id: @extensions.values.map { |row| row[:id] }).naked
            previous = dataset.to_hash(%i[extension_id name])
            rows = {}
            extensions.each do |entry|
              extension = @extensions.fetch(entry[:name])
              entry[:runners].each do |key, info|
                name = key.to_s
                identity = [extension[:id], name]
                route = runner_route(extension: extension, name: name, info: info, previous: previous[identity])
                rows[identity] = { extension_id: extension[:id], name: name, namespace: info.fetch(:runner_class).to_s, routing_key: route }
              end
            end
            created, = write(model: model, previous: previous, rows: rows) { |row| row.merge(queue: row[:name], uri: row[:name]) }
            @runners = created.positive? ? dataset.to_hash(%i[extension_id name]) : previous.merge(rows) { |_, old, row| old.merge(row) }
            @counts[:runners] = rows.size
          end

          def runner_route(extension:, name:, info:, previous:)
            # A shared exchange can carry routes under the component's own prefix.
            existing = previous&.dig(:routing_key)
            return existing unless info.key?(:routing_key)

            prefix = registration_prefix(namespace: extension[:namespace], info: info)
            generated = "#{prefix}.runners.#{name}" if prefix
            catalog = "#{extension[:name]}.#{name}"
            return existing unless [nil, '', generated, catalog].include?(existing)
            return existing unless extension[:exchange] == (info[:exchange] || prefix)
            return existing if previous && ![nil, '', name].include?(previous[:queue])
            return if info[:remote_invocable] == false || @components[extension[:namespace]]&.remote_invocable? == false

            # An explicit nil means a literal actor with its own transport binding.
            info[:routing_key]
          end

          def register_functions(extensions:)
            model = Legion::Data::Model::Function
            previous = model.where(runner_id: @runners.values.map { |row| row[:id] })
                            .select(:id, :runner_id, :name, :args, :active, :remote_invocable).naked.to_hash(%i[runner_id name])
            rows = {}
            extensions.each do |entry|
              extension_id = @extensions.fetch(entry[:name]).fetch(:id)
              component = @components[entry[:namespace]]
              admitted = if component && Legion::Extensions.respond_to?(:registration_runners)
                           Legion::Extensions.registration_runners(component: component)
                         else
                           {}
                         end
              entry[:runners].each do |name, info|
                runner_id = @runners.fetch([extension_id, name.to_s]).fetch(:id)
                local_runner = component&.runners&.dig(name.to_sym, :runner_module)
                remote = info[:remote_invocable] != false && component&.remote_invocable? != false
                info[:class_methods]&.each do |method, details|
                  key = [runner_id, method.to_s]
                  enabled = remote && local_runner&.definition_for(method)&.dig(:remote_invocable) != false
                  local = current_local_subscription?(extension: @extensions.fetch(entry[:name]), runner: @runners.fetch([extension_id, name.to_s]),
                                                      method: method, requested: info, registered: admitted[name.to_sym])
                  rows[key] = function_row(key: key, details: details, remote: enabled, previous: previous[key], local: local)
                end
              end
            end
            write(model: model, previous: previous, rows: rows)
            @counts[:functions] = rows.size
          end

          def function_row(key:, details:, remote:, previous:, local:)
            args = previous&.dig(:args)
            if details&.dig(:args)
              arguments = Legion::Extensions::Lex::Runners::Function.build_args(raw_args: details[:args])
              args = json_dump(arguments.fetch(:formatted_args))
            end
            prior_allowed = previous&.dig(:remote_invocable) != false || (previous[:active] == true && local)
            callable = remote && prior_allowed && details&.dig(:remote_invocable) != false
            { runner_id: key.first, name: key.last, args: args, remote_invocable: callable }
          end

          # Only the loaded host's admitted subscription can restore derived
          # availability. A remote descriptor or a disabled/custom row cannot.
          def current_local_subscription?(extension:, runner:, method:, requested:, registered:)
            return false unless extension[:active] == true && runner[:active] == true && registered.is_a?(Hash)
            return false unless requested[:remote_invocable] == true && requested.dig(:class_methods, method, :remote_invocable) == true
            return false unless registered[:remote_invocable] == true && registered.dig(:class_methods, method.to_sym, :remote_invocable) == true
            return false unless registered[:routing_key].is_a?(String) && !registered[:routing_key].empty?

            exchange = registered[:exchange] || registration_prefix(namespace: extension[:namespace], info: registered)
            runner[:namespace] == registered[:runner_class].to_s && runner[:routing_key] == registered[:routing_key] &&
              extension[:exchange] == exchange
          end

          # Keep existing primary keys, active flags and operator-owned columns.
          # A bounded INSERT or UPDATE replaces a round trip per function.
          def write(model:, previous:, rows:)
            inserts = []
            changes = {}
            rows.each do |key, row|
              old = previous[key]
              unless old
                inserts << (block_given? ? yield(row) : row)
                next
              end

              diff = row.reject { |column, value| old[column] == value }
              changes[old[:id]] = diff unless diff.empty?
            end

            inserts.each_slice(@batch_size) do |batch|
              check_dispatch
              model.multi_insert(batch)
            end
            changes.each_slice(@batch_size) do |batch|
              check_dispatch
              update_rows(model: model, changes: batch.to_h)
            end
            [inserts.size, changes.size]
          end

          def update_rows(model:, changes:)
            columns = changes.values.flat_map(&:keys).uniq
            assignments = columns.to_h do |column|
              mapping = changes.select { |_, diff| diff.key?(column) }.transform_values { |diff| diff[column] }
              [column, Sequel.case(mapping, Sequel[column], :id)]
            end
            model.where(id: changes.keys).update(assignments)
          end

          def check_dispatch
            raise Sequel::Rollback unless Legion::Extensions.dispatch_allowed?('lex')
          end
        end
      end
    end
  end
end
