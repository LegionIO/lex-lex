# frozen_string_literal: true

require 'legion/extensions/lex/version'
require 'legion/extensions/lex/runners/extension'
require 'legion/extensions/lex/runners/runner'
require 'legion/extensions/lex/runners/function'
require 'legion/extensions/lex/runners/register'
require 'legion/extensions/lex/runners/sync'
require 'legion/extensions/lex/actors/agent_watcher'

module Legion
  module Extensions
    module Lex
      extend Legion::Extensions::Core if Legion::Extensions.const_defined?(:Core, false)

      def self.default_settings
        { registration_batch_size: 250, sync_delay_seconds: 5.0, agent_watch_interval_seconds: 30 }
      end

      def self.data_required? # rubocop:disable Legion/Extension/DataRequiredWithoutMigrations
        true
      end
    end
  end
end
