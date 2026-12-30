# frozen_string_literal: true

Gem::Specification.new do |spec|
  spec.name = "bundler-why-not"
  spec.version = "0.1.0"
  spec.authors = ["Muhammad Zain Ul Abidin"]
  spec.summary = "Shows which gems block an upgrade, and which release unblocks it"
  spec.description = "A Bundler plugin. `bundle why-not rails 8.1` lists the gems in your Gemfile.lock " \
                     "that don't allow that version, and the first release of each one that does."
  spec.homepage = "https://github.com/iamzayn19/bundler-why-not"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2"
  spec.metadata = { "source_code_uri" => spec.homepage, "rubygems_mfa_required" => "true" }
  spec.files = Dir["lib/**/*.rb"] + %w[plugins.rb README.md LICENSE]
end
