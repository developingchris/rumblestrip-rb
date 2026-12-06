require_relative "lib/rumblestrip/version"

Gem::Specification.new do |s|
  s.name        = "rumblestrip"
  s.version     = Rumblestrip::VERSION
  s.summary     = "Local, CODEOWNERS-aware diff linter inspired by Danger"
  s.description = "Write Strips in a Rumblefile that inspect what changed on your branch and warn or fail on heuristic rules, scoped to the teams in CODEOWNERS."
  s.authors     = ["Chris Chandler"]
  s.license     = "MIT"
  s.homepage    = "https://github.com/developingchris/rumblestrip-rb"
  s.metadata    = {
    "homepage_uri"          => s.homepage,
    "source_code_uri"       => s.homepage,
    "rubygems_mfa_required" => "true"
  }
  s.files       = Dir["lib/**/*.rb", "exe/*", "examples/*", "LICENSE", "README.md"]
  s.bindir      = "exe"
  s.executables = ["rumble"]
  s.required_ruby_version = ">= 3.0"
end
