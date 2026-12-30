# frozen_string_literal: true

require 'legion/extensions/lex/helpers/registration'

module Legion
  module Extensions
    module Lex
      module Runners
        module Sync
          include Legion::Extensions::Helpers::Lex

          def sync(**)
            return { success: false, reason: 'legion-data not connected' } unless data_connected?

            components = Legion::Extensions::Lex::Helpers::Registration.loaded_components
            extensions = components.filter_map do |component|
              # Remove the builder fallback when LegionIO 1.9.65 is the minimum host.
              runners = if Legion::Extensions.respond_to?(:registration_runners)
                          Legion::Extensions.registration_runners(component: component)
                        else
                          component.runners
                        end
              next if runners.empty?

              { name: component.extension_name, namespace: component.name, runners: runners }
            end
            return { success: true, synced: 0, created: 0, updated: 0 } if extensions.empty?

            counts = Legion::Extensions::Lex::Helpers::Registration.new(components: components).save(extensions: extensions)
            return { success: false, reason: 'registration cancelled' } unless counts

            log.info "[lex] synced extensions=#{counts[:extensions]} runners=#{counts[:runners]} functions=#{counts[:functions]}"
            { success: true, synced: counts[:extensions], created: counts[:created], updated: counts[:updated] }
          end
        end
      end
    end
  end
end
