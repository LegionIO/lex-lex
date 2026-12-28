# frozen_string_literal: true

source 'https://rubygems.org'

gemspec

gem 'rubocop-legion'

# Prerelease MRI can use an ABI newer than the packaged native binaries.
gem 'sqlite3', force_ruby_platform: RUBY_ENGINE == 'ruby' && RUBY_PATCHLEVEL.negative?
