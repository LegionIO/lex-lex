# frozen_string_literal: true

require 'legion/extensions/lex/helpers/registration'

module Legion
  module Extensions
    module Lex
      module Runners
        module Register
          include Legion::Extensions::Helpers::Lex

          def save(opts:, **)
            batch = opts.is_a?(Array) ? opts : [opts]
            return { success: false, reason: 'no opts provided' } if batch.empty? || opts.nil? || opts == {}
            return { success: false, reason: 'invalid registration' } unless batch.all?(Hash)

            extensions = batch.reject(&:empty?).map { |runners| descriptor(runners: runners) }
            return { success: false, reason: 'no opts provided' } if extensions.empty?
            return { success: false, reason: 'invalid registration' } if extensions.any?(&:nil?)
            return { success: false, reason: 'conflicting namespaces' } if conflicting_namespaces?(extensions: extensions)

            components = Legion::Extensions::Lex::Helpers::Registration.loaded_components
            registration = Legion::Extensions::Lex::Helpers::Registration.new(components: components)
            counts = registration.save(extensions: extensions)
            return { success: false, reason: 'registration cancelled' } unless counts

            log.info "[lex] registered extensions=#{counts[:extensions]} runners=#{counts[:runners]} functions=#{counts[:functions]}"
            key = extensions.one? ? :extension_id : :extensions
            { success: true, **counts.slice(key, :runners, :functions) }
          end

          private

          def conflicting_namespaces?(extensions:)
            extensions.group_by { |entry| entry[:name] }.any? { |_, group| group.map { |entry| entry[:namespace] }.uniq.size > 1 }
          end

          def descriptor(runners:)
            entries = runners.select { |_, info| info.is_a?(Hash) }
            first = entries.values.first
            return unless first

            name = first[:extension_name].to_s
            namespace = first[:extension_class].to_s
            return if name.empty? || namespace.empty?

            return unless entries.values.all? { |info| info[:exchange] == first[:exchange] }
            return unless entries.all? { |key, info| valid_runner?(key: key.to_s, info: info, name: name, namespace: namespace) }

            { name: name, namespace: namespace, runners: entries }
          end

          def valid_runner?(key:, info:, name:, namespace:)
            target = info[:runner_class].to_s
            info[:extension_name].to_s == name && info[:extension_class].to_s == namespace &&
              !key.empty? && !target.empty? && info.fetch(:runner_name, key).to_s == key &&
              (!target.start_with?('Legion::Extensions::') || target.start_with?("#{namespace}::Runners::")) &&
              valid_route?(info: info) &&
              valid_methods?(methods: info[:class_methods])
          end

          def valid_route?(info:)
            (info[:settings_path].nil? || info[:settings_path].is_a?(Array)) &&
              %i[exchange routing_key].all? { |key| info[key].nil? || (info[key].is_a?(String) && !info[key].strip.empty?) }
          end

          def valid_methods?(methods:)
            methods.nil? || (methods.is_a?(Hash) && methods.all? do |name, details|
              !name.to_s.empty? && details.is_a?(Hash) && valid_arguments?(args: details.fetch(:args, []))
            end)
          end

          def valid_arguments?(args:)
            args.is_a?(Array) && args.all? do |argument|
              argument.is_a?(Array) && argument.size.between?(1, 2) &&
                %w[req opt rest keyreq key keyrest nokey block].include?(argument.first.to_s) &&
                (argument[1].nil? || argument[1].is_a?(String) || argument[1].is_a?(Symbol))
            end
          end
        end
      end
    end
  end
end
