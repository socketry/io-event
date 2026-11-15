# frozen_string_literal: true

# Released under the MIT License.
# Copyright, 2021-2026, by Samuel Williams.

source "https://rubygems.org"

gemspec

group :maintenance, optional: true do
	gem "bake-gem-github", "~> 0.6.0"
	gem "bake-modernize"
	gem "bake-releases"
	
	gem "decode"
	
	gem "agent-context"
	
	gem "utopia-project"
end

group :test do
	gem "sus", "0.37.1"
	gem "sus-fixtures-benchmark"
	gem "covered"
	
	gem "rubocop"
	gem "rubocop-md"
	gem "rubocop-socketry"
	
	gem "bake-test"
	gem "bake-test-external"
	gem "async"
end
