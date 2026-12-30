# frozen_string_literal: true

require 'legion/extensions/actors/once'

module Legion
  module Extensions
    module Lex
      module Actor
        class Sync < Legion::Extensions::Actors::Once
          def runner_class
            Legion::Extensions::Lex::Runners::Sync
          end

          def runner_function
            'sync'
          end

          def use_runner?
            false
          end

          def check_subtask?
            false
          end

          def generate_task?
            false
          end

          # Remove this fallback once LegionIO 1.9.65 is the minimum host.
          # That host registers through the local runner, even without transport.
          def enabled? # rubocop:disable Legion/Extension/ActorEnabledSideEffects -- data_connected? only reads the connection flag.
            data_connected? == true && !Legion::Extensions.respond_to?(:registration_runners)
          end

          def delay
            settings[:sync_delay_seconds]
          end
        end
      end
    end
  end
end
