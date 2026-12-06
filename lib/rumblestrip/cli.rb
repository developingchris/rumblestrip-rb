require "optparse"
require "json"
require "stringio"

module Rumblestrip
  class CLI
    BANNER = "LET'S GET READY TO RUMBLE>>>".freeze
    TEMPLATE = File.read(File.expand_path("../../examples/Rumblefile", __dir__))

    def initialize(argv, out: $stdout, err: $stderr, in_io: $stdin)
      @argv, @out, @err, @in = argv.dup, out, err, in_io
      @opts = { file: "Rumblefile" }
    end

    def run
      @out.puts BANNER unless @argv.include?("gate") # gate speaks only on failure
      parser.parse!(@argv)
      case (cmd = @argv.shift || "check")
      when "check" then check
      when "init"  then init
      when "list"  then list
      when "owners" then owners
      when "install-hooks" then install_hooks
      when "gate" then gate
      else @err.puts "unknown command #{cmd.inspect}\n#{parser}"; 2
      end
    rescue Error, OptionParser::ParseError => e
      @err.puts "rumble: #{e.message}"
      2
    end

    private

    def parser
      @parser ||= OptionParser.new do |o|
        o.banner = "Usage: rumble [check|init|list|owners PATH|install-hooks|gate] [options]"
        o.on("-b", "--base REF", "Base ref to diff against (default: origin/HEAD, main, master)") { |v| @opts[:base] = v }
        o.on("-t", "--team TEAM", "Only run strips for this CODEOWNERS team") { |v| @opts[:team] = v }
        o.on("-f", "--file PATH", "Rumblefile path (default: Rumblefile)") { |v| @opts[:file] = v }
        o.on("-q", "--quiet", "Only show failures (text output)") { @opts[:quiet] = true }
        o.on("-j", "--json", "Emit one JSON document after the banner line") { @opts[:json] = true }
        o.on("--claude", "install-hooks: also add a Claude Code PreToolUse gate") { @opts[:claude] = true }
        o.on("--hooks-dir DIR", "install-hooks: git hooks directory (default: .githooks)") { |v| @opts[:hooks_dir] = v }
        o.on("--force", "install-hooks: overwrite hooks rumble didn't write") { @opts[:force] = true }
        o.on("-v", "--version") { @out.puts VERSION; exit 0 }
      end
    end

    def check
      rumblefile = Rumblefile.load(@opts[:file])
      diff = Diff.new(base: @opts[:base])
      codeowners = Codeowners.find(diff.root)
      result = Runner.new(rumblefile: rumblefile, diff: diff, codeowners: codeowners, team: @opts[:team]).run
      reporter = @opts[:json] ? JsonReporter.new(io: @out) : Reporter.new(io: @out, quiet: @opts[:quiet])
      reporter.report(result, diff)
      result.failed? ? 1 : 0
    end

    def install_hooks
      Hooks.new(root: Diff.new(base: @opts[:base]).root, out: @out, dir: @opts[:hooks_dir] || ".githooks",
                claude: @opts[:claude], force: @opts[:force]).install
    end

    # Claude Code PreToolUse hook: reads the tool call JSON on stdin; blocks (exit 2, report on
    # stderr so the agent sees it) `git commit`/`git push` while any strip fails.
    def gate
      return 0 if ENV["RUMBLE_SKIP"] && !ENV["RUMBLE_SKIP"].empty?
      command = JSON.parse(@in.read).dig("tool_input", "command").to_s
      return 0 unless command.match?(Hooks::CLAUDE_COMMAND_RE)
      buffer = StringIO.new
      code = CLI.new(%w[-q] + gate_passthrough, out: buffer, err: buffer).run
      return 0 if code.zero?
      @err.puts buffer.string, "rumble failed: fix the failures above before committing or pushing."
      2
    rescue JSON::ParserError
      0
    end

    def gate_passthrough
      args = []
      args += ["-b", @opts[:base]] if @opts[:base]
      args += ["-f", @opts[:file]] if @opts[:file] != "Rumblefile"
      args
    end

    def init
      raise Error, "#{@opts[:file]} already exists" if File.exist?(@opts[:file])
      File.write(@opts[:file], TEMPLATE)
      @out.puts "wrote #{@opts[:file]}"
      0
    end

    def list
      Rumblefile.load(@opts[:file]).strips.each do |s|
        @out.puts "#{s.team || '(everyone)'}\t#{s.name}"
      end
      0
    end

    def owners
      path = @argv.shift or raise Error, "usage: rumble owners PATH"
      co = Codeowners.find(Diff.new(base: @opts[:base]).root) or raise Error, "no CODEOWNERS found"
      @out.puts co.owners_for(path).join(" ")
      0
    end
  end
end
