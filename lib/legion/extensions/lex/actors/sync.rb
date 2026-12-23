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

          # Hosts before 1.9.65 do not publish the boot catalog. Retire this
          # fallback when all supported hosts publish registration_runners.
          def enabled? # rubocop:disable Legion/Extension/ActorEnabledSideEffects -- both connection predicates read settings only.
            data_connected? == true && !(Legion::Extensions.respond_to?(:registration_runners) && transport_connected?)
          end

          def delay
            settings[:sync_delay_seconds]
          end
        end
      end
    end
  end
end
