# frozen_string_literal: true

source "https://rubygems.org"

ruby file: ".ruby-version"

# Specify your gem's dependencies in rubocop-neeto.gemspec
gemspec

gem "rake", "~> 13.0"

gem "minitest", "~> 5.16"

gem "rspec"

gem "rubocop", "~> 1.21"

gem "yard", "~> 0.9.44"

gem "webrick", "~> 1.8"

gem "rack", "3.1.23"

gem "thor", ">= 1.3.2"

# Ruby 4.0 no longer ships benchmark as a default gem; rubocop needs it.
gem "benchmark"

# yard server needs it; Rack 3 moved Rack::Server into rackup.
gem "rackup"
