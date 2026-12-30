# frozen_string_literal: true

require 'bundler/setup'
ENV['LEGION_DNS_BOOTSTRAP'] = 'false'
require 'legion/logging'
require 'legion/json'
require 'legion/json/helper'
require 'legion/settings'
Legion::Settings.loader = Legion::Settings::Loader.new
require 'legion/data'
require 'legion/data/helper'
Sequel.extension :migration

# Exercise the real catalog schema without touching a configured database.
LEX_SPEC_DB = Sequel.sqlite
Sequel::Model.db = LEX_SPEC_DB
migrations = File.join(Gem.loaded_specs.fetch('legion-data').full_gem_path, 'lib/legion/data/migrations')
Sequel::Migrator.run(LEX_SPEC_DB, migrations, target: 6)
Sequel::Migrator.run(LEX_SPEC_DB, migrations, current: 48, target: 50)
Sequel::Migrator.run(LEX_SPEC_DB, migrations, current: 56, target: 57)
require 'legion/data/models/extension'
require 'legion/data/models/runner'
require 'legion/data/models/function'

module Legion
  module Extensions
    module Helpers
      module Segments
        def self.segments_to_amqp_prefix(segments)
          "lex.#{segments.join('.')}"
        end
      end

      module Lex
        include Legion::Data::Helper
        include Legion::JSON::Helper
        include Legion::Logging::Helper

        def self.included(base)
          base.extend base if base.instance_of?(Module)
        end

        def settings
          Legion::Extensions::Lex.default_settings
        end
      end
    end

    module Core; end

    module Actors
      class Every
        include Legion::Extensions::Helpers::Lex
      end

      class Once
        include Legion::Extensions::Helpers::Lex
      end

      class Subscription
        include Legion::Extensions::Helpers::Lex
      end
    end

    def self.find_extensions = []
    def self.loaded_extension_modules = []
    def self.dispatch_allowed?(_name) = true
  end
end

require 'legion/extensions/lex'

RSpec.configure do |config|
  config.example_status_persistence_file_path = '.rspec_status'
  config.disable_monkey_patching!
  config.expect_with(:rspec) { |c| c.syntax = :expect }

  config.around do |example|
    LEX_SPEC_DB.transaction(rollback: :always, auto_savepoint: true) { example.run }
  end
end
