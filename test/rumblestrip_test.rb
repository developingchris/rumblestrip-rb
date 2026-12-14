require "minitest/autorun"
require "tmpdir"
require "fileutils"
require "stringio"
require "rumblestrip"

class CodeownersTest < Minitest::Test
  def test_last_match_wins_and_patterns
    co = Rumblestrip::Codeowners.new(<<~C)
      * @org/all
      /app/controllers/ @org/web
      *.js @org/js
      app/jobs/** @org/jobs
    C
    assert_equal ["@org/all"], co.owners_for("README.md")
    assert_equal ["@org/web"], co.owners_for("app/controllers/a/b.rb")
    assert_equal ["@org/js"], co.owners_for("x/y/z.js")
    assert_equal ["@org/jobs"], co.owners_for("app/jobs/a_job.rb")
  end
end

class EndToEndTest < Minitest::Test
  def sh(*c) = system(*c, out: File::NULL, err: File::NULL) || raise("failed: #{c}")

  def test_strips_scope_to_team_and_inspect_diff
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        sh "git", "init", "-q", "-b", "main"
        sh "git", "config", "user.email", "t@t"; sh "git", "config", "user.name", "t"
        FileUtils.mkdir_p %w[app/jobs app/controllers]
        File.write("CODEOWNERS", "app/jobs/ @org/jobs\napp/controllers/ @org/web\n")
        File.write("app/jobs/a_job.rb", "class AJob\nend\n")
        sh "git", "add", "."; sh "git", "commit", "-qm", "init"
        sh "git", "checkout", "-q", "-b", "feature"
        File.write("app/jobs/a_job.rb", "class AJob\n  private\n  def x; end\nend\n")
        File.write("app/controllers/new_controller.rb", "class NewController; end\n") # untracked
        File.write("Rumblefile", <<~R)
          strip "jobs", team: "@org/jobs" do
            changed("app/jobs/*.rb").each do |f|
              l = diff(f).added_lines.find { |x| x.text =~ /private/ }
              fail "private", file: f, line: l.number if l
            end
          end
          strip "web", team: "@org/web" do
            warn "saw \#{added_files.join(',')}"
          end
          strip "boom" do raise "oops" end
        R
        diff = Rumblestrip::Diff.new(base: "main")
        result = Rumblestrip::Runner.new(rumblefile: Rumblestrip::Rumblefile.load("Rumblefile"),
          diff: diff, codeowners: Rumblestrip::Codeowners.find(diff.root)).run
        msgs = result.findings.map { |f| [f.strip, f.severity, f.message, f.line] }
        assert_includes msgs, ["jobs", :fail, "private", 2]
        assert_includes msgs, ["web", :warn, "saw app/controllers/new_controller.rb", nil]
        assert(msgs.any? { |m| m[0] == "boom" && m[2].include?("oops") })
        assert result.failed?
        out = StringIO.new
        Rumblestrip::Reporter.new(io: out, color: false).report(result, diff)
        assert_match(/FAIL private/, out.string)
      end
    end
  end
end

class CliOutputTest < Minitest::Test
  def run_cli(*args)
    out, err = StringIO.new, StringIO.new
    code = Rumblestrip::CLI.new(args, out: out, err: err).run
    [code, out.string, err.string]
  end

  def test_banner_first_even_on_error
    code, out, err = run_cli("-f", "/nonexistent/Rumblefile")
    assert_equal 2, code
    assert out.start_with?("LET'S GET READY TO RUMBLE>>>\n")
    assert_match(/no Rumblefile/, err)
  end

  def test_json_and_quiet
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        system("git init -q -b main && git config user.email t@t && git config user.name t && git commit -qm i --allow-empty", exception: true)
        File.write("a.rb", "x\n")
        File.write("Rumblefile", %(strip("s") { warn "w"; fail "f", file: "a.rb", line: 1 }))
        _, out, = run_cli("--json", "-b", "main")
        banner, json = out.split("\n", 2)
        assert_equal "LET'S GET READY TO RUMBLE>>>", banner
        doc = JSON.parse(json)
        assert_equal false, doc["passed"]
        assert_equal %w[warn fail], doc["findings"].map { |f| f["severity"] }
        _, qout, = run_cli("-q", "-b", "main")
        assert_match(/FAIL f/, qout)
        refute_match(/WARN/, qout)
      end
    end
  end
end

class HooksTest < Minitest::Test
  def run_cli(*args, stdin: "")
    out, err = StringIO.new, StringIO.new
    code = Rumblestrip::CLI.new(args, out: out, err: err, in_io: StringIO.new(stdin)).run
    [code, out.string, err.string]
  end

  def in_repo
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        system("git init -q -b main && git config user.email t@t && git config user.name t && git commit -qm i --allow-empty", exception: true)
        File.write("a.rb", "x\n")
        yield
      end
    end
  end

  def test_install_hooks_writes_git_hooks_and_sets_hooks_path
    in_repo do
      code, out, = run_cli("install-hooks")
      assert_equal 0, code
      assert_match(/set core.hooksPath=.githooks/, out)
      %w[pre-commit pre-push].each do |h|
        assert File.executable?(".githooks/#{h}")
        assert_match(/exec rumble -q/, File.read(".githooks/#{h}"))
      end
      assert_equal ".githooks", `git config core.hooksPath`.strip
      assert_equal 0, run_cli("install-hooks").first # idempotent over its own files
    end
  end

  def test_install_hooks_refuses_foreign_hook_without_force
    in_repo do
      FileUtils.mkdir_p(".githooks")
      File.write(".githooks/pre-commit", "#!/bin/sh\necho mine\n")
      code, _, err = run_cli("install-hooks")
      assert_equal 2, code
      assert_match(/--force/, err)
      assert_equal 0, run_cli("install-hooks", "--force").first
    end
  end

  def test_install_claude_merges_settings_once
    in_repo do
      FileUtils.mkdir_p(".claude")
      File.write(".claude/settings.json", JSON.generate("permissions" => { "allow" => ["Bash(ls)"] }))
      2.times { run_cli("install-hooks", "--claude") }
      s = JSON.parse(File.read(".claude/settings.json"))
      assert_equal ["Bash(ls)"], s["permissions"]["allow"]
      assert_equal 1, s["hooks"]["PreToolUse"].size
      assert_equal "rumble gate", s["hooks"]["PreToolUse"][0]["hooks"][0]["command"]
    end
  end

  def test_gate_blocks_git_commit_on_failure_only
    in_repo do
      File.write("Rumblefile", %(strip("s") { fail "bad", file: "a.rb", line: 1 }))
      commit = JSON.generate("tool_input" => { "command" => "git commit -m x" })
      code, out, err = run_cli("gate", "-b", "main", stdin: commit)
      assert_equal 2, code
      assert_equal "", out
      assert_match(/FAIL bad/, err)
      assert_equal 0, run_cli("gate", "-b", "main", stdin: JSON.generate("tool_input" => { "command" => "ls" })).first
      assert_equal 0, run_cli("gate", "-b", "main", stdin: "not json").first
    end
  end
end

class ImportTest < Minitest::Test
  def with_files(files)
    Dir.mktmpdir do |dir|
      files.each do |path, body|
        FileUtils.mkdir_p(File.join(dir, File.dirname(path)))
        File.write(File.join(dir, path), body)
      end
      yield File.join(dir, "Rumblefile")
    end
  end

  def load_strips(path) = Rumblestrip::Rumblefile.load(path).strips.map { |s| [s.name, s.team] }

  def test_import_is_relative_nested_sorted_and_inherits_team
    with_files(
      "Rumblefile" => %(team("@org/jobs") { import "rumble/jobs/*.rumble" }\nstrip("root") { }),
      "rumble/jobs/b.rumble" => %(strip("b") { }),
      "rumble/jobs/a.rumble" => %(import "../nested.rumble"\nstrip("a") { }),
      "rumble/nested.rumble" => %(strip("nested") { })
    ) do |root|
      assert_equal [["nested", "@org/jobs"], ["a", "@org/jobs"], ["b", "@org/jobs"], ["root", nil]], load_strips(root)
    end
  end

  def test_repeat_and_cyclic_imports_evaluate_once
    with_files(
      "Rumblefile" => %(import "a.rumble", "*.rumble"),
      "a.rumble" => %(import "Rumblefile"\nstrip("a") { })
    ) do |root|
      assert_equal [["a", nil]], load_strips(root)
    end
  end

  def test_import_matching_nothing_is_an_error
    with_files("Rumblefile" => %(import "rumble/*.rumble")) do |root|
      error = assert_raises(Rumblestrip::Error) { load_strips(root) }
      assert_match(/matched no files/, error.message)
    end
  end

  def test_same_strip_name_in_two_teams_reports_separately
    findings = %w[@org/a @org/b].map do |team|
      Rumblestrip::Finding.new(severity: :warn, message: "w", strip: "specs", team: team)
    end
    out = StringIO.new
    result = Rumblestrip::Result.new(findings: findings, ran: [], skipped: [])
    diff = Struct.new(:paths, :base).new([], "main")
    Rumblestrip::Reporter.new(io: out, color: false).report(result, diff)
    assert_match(/specs  @org\/a/, out.string)
    assert_match(/specs  @org\/b/, out.string)
  end
end
