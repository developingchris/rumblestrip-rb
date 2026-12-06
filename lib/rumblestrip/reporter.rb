require "json"

module Rumblestrip
  class Reporter
    STYLE = {
      fail:    ["\e[31m", "FAIL", "✖"],
      warn:    ["\e[33m", "WARN", "▲"],
      message: ["\e[36m", "NOTE", "•"]
    }.freeze

    def initialize(io: $stdout, color: io.respond_to?(:tty?) && io.tty?, quiet: false)
      @io, @color, @quiet = io, color, quiet
    end

    def report(result, diff)
      all = result.findings
      shown = @quiet ? all.select { |f| f.severity == :fail } : all
      @io.puts paint("\e[1m", "Rumblestrip — #{diff.paths.size} changed file(s) vs #{diff.base}")
      shown.group_by(&:strip).each do |name, fs|
        team = fs.first.team
        @io.puts "\n#{paint("\e[1m", name)}#{team ? paint("\e[2m", "  #{team}") : ''}"
        fs.each do |f|
          color, label, icon = STYLE[f.severity]
          where = f.file ? "  (#{f.file}#{":#{f.line}" if f.line})" : ""
          @io.puts "  #{paint(color, "#{icon} #{label}")} #{f.message}#{paint("\e[2m", where)}"
        end
      end
      counts = %i[fail warn message].to_h { |s| [s, all.count { |f| f.severity == s }] }
      @io.puts "\n#{result.ran.size} strip(s) ran, #{result.skipped.size} skipped: " \
               "#{counts[:fail]} failure(s), #{counts[:warn]} warning(s), #{counts[:message]} note(s)"
    end

    private

    def paint(code, text) = @color ? "#{code}#{text}\e[0m" : text
  end

  # One JSON document on stdout (after the banner line).
  class JsonReporter
    def initialize(io: $stdout)
      @io = io
    end

    def report(result, diff)
      counts = %i[fail warn message].to_h { |s| [s, result.findings.count { |f| f.severity == s }] }
      @io.puts JSON.pretty_generate(
        version: VERSION,
        passed: !result.failed?,
        base: diff.base,
        merge_base: diff.merge_base,
        changed_files: diff.files.transform_values { |f| f.status.to_s },
        summary: counts.merge(ran: result.ran.size, skipped: result.skipped.size),
        ran: result.ran.map { |s| { name: s.name, team: s.team } },
        skipped: result.skipped.map { |s| { name: s.name, team: s.team } },
        findings: result.findings.map do |f|
          { severity: f.severity.to_s, strip: f.strip, team: f.team, message: f.message, file: f.file, line: f.line }
        end
      )
    end
  end
end
