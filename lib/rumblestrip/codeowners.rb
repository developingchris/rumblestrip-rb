module Rumblestrip
  # Parses a GitHub-style CODEOWNERS file. Last matching rule wins.
  class Codeowners
    LOCATIONS = %w[CODEOWNERS .github/CODEOWNERS docs/CODEOWNERS].freeze
    Rule = Struct.new(:pattern, :regex, :owners)

    def self.find(root)
      path = LOCATIONS.map { |l| File.join(root, l) }.find { |p| File.file?(p) }
      path && new(File.read(path))
    end

    def initialize(text)
      @rules = text.each_line.filter_map { |line| parse_line(line) }
    end

    def owners_for(path)
      rule = @rules.reverse_each.find { |r| r.regex.match?(path) }
      rule ? rule.owners : []
    end

    def teams
      @rules.flat_map(&:owners).uniq
    end

    private

    def parse_line(line)
      line = line.sub(/(?<!\\)#.*/, "").strip
      return if line.empty?
      pattern, *owners = line.split(/\s+/)
      Rule.new(pattern, to_regex(pattern), owners)
    end

    def to_regex(pattern)
      dir_only = pattern.end_with?("/")
      pat = pattern.chomp("/")
      anchored = pat.start_with?("/") || pat.include?("/")
      pat = pat.delete_prefix("/")

      body = pat.gsub(%r{\*\*/|/\*\*|\*\*|\*|\?|[^*?]+}) do |tok|
        case tok
        when "**/" then "(?:.*/)?"
        when "/**" then "/.*"
        when "**"  then ".*"
        when "*"   then "[^/]*"
        when "?"   then "[^/]"
        else Regexp.escape(tok)
        end
      end
      prefix = anchored ? "\\A" : "\\A(?:.*/)?"
      suffix = dir_only ? "/.*\\z" : "(?:/.*)?\\z"
      Regexp.new(prefix + body + suffix)
    end
  end
end
