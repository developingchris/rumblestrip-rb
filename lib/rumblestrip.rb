require_relative "rumblestrip/version"
require_relative "rumblestrip/codeowners"
require_relative "rumblestrip/diff"
require_relative "rumblestrip/strip"
require_relative "rumblestrip/context"
require_relative "rumblestrip/rumblefile"
require_relative "rumblestrip/runner"
require_relative "rumblestrip/reporter"
require_relative "rumblestrip/hooks"
require_relative "rumblestrip/cli"

module Rumblestrip
  class Error < StandardError; end
end
