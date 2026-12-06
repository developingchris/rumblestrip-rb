module Rumblestrip
  Result = Struct.new(:findings, :ran, :skipped, keyword_init: true) do
    def failed? = findings.any? { |f| f.severity == :fail }
  end

  class Runner
    def initialize(rumblefile:, diff:, codeowners:, team: nil)
      @rumblefile, @diff, @codeowners, @team = rumblefile, diff, codeowners, team
    end

    def run
      findings, ran, skipped = [], [], []
      @rumblefile.strips.each do |strip|
        if strip.team && @codeowners.nil?
          raise Error, "strip #{strip.name.inspect} is scoped to #{strip.team} but no CODEOWNERS file was found"
        end
        next skipped << strip if @team && strip.team != @team

        ctx = Context.new(strip: strip, diff: @diff, codeowners: @codeowners)
        # A team-scoped strip with nothing of theirs changed has nothing to say.
        next skipped << strip if strip.team && ctx.changed_files.empty? && ctx.deleted_files.empty?

        @rumblefile.helper_modules.each { |m| ctx.extend(m) }
        begin
          ctx.instance_exec(&strip.block)
        rescue StandardError => e
          ctx.fail("strip raised #{e.class}: #{e.message}")
        end
        ran << strip
        findings.concat(ctx.findings)
      end
      Result.new(findings: findings, ran: ran, skipped: skipped)
    end
  end
end
