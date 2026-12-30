# frozen_string_literal: true

module Legion
  module Extensions
    module Lex
      module Actor
        class Register < Legion::Extensions::Actors::Subscription
          def function = 'save'
          def check_subtask? = false
          def generate_task? = false
        end
      end
    end
  end
end
