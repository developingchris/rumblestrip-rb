module Rumblestrip
  Strip = Struct.new(:name, :team, :block, :source_line, keyword_init: true)

  Finding = Struct.new(:severity, :message, :strip, :team, :file, :line, keyword_init: true)
end
