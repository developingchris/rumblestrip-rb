require "fileutils"
require "json"
require "open3"

module Rumblestrip
  # Installs gates that run `rumble` before `git commit` / `git push`.
  #
  #   rumble install-hooks            # git pre-commit + pre-push in .githooks/, sets core.hooksPath
  #   rumble install-hooks --claude   # also a Claude Code PreToolUse hook in .claude/settings.json
  class Hooks
    GIT_HOOKS = %w[pre-commit pre-push].freeze
    MARKER = "# installed by `rumble install-hooks`".freeze
    CLAUDE_COMMAND_RE = /(\A|[;&|]|\s)git\s+(-C\s+\S+\s+)?(commit|push)\b/

    def initialize(root:, out:, dir: ".githooks", claude: false, force: false)
      @root, @out, @dir, @claude, @force = root, out, dir, claude, force
    end

    def install
      install_git_hooks
      install_claude_hook if @claude
      0
    end

    # The command the hooks should invoke: the project binstub when present, else the gem's `rumble`.
    def rumble_cmd
      File.executable?(File.join(@root, "bin", "rumble")) ? "bin/rumble" : "rumble"
    end

    private

    def install_git_hooks
      dir = File.join(@root, @dir)
      FileUtils.mkdir_p(dir)
      GIT_HOOKS.each do |name|
        path = File.join(dir, name)
        if File.exist?(path) && !@force && !File.read(path).include?(MARKER)
          raise Error, "#{File.join(@dir, name)} exists and wasn't written by rumble; use --force to replace it"
        end
        File.write(path, git_hook_script(name))
        File.chmod(0o755, path)
        @out.puts "wrote #{File.join(@dir, name)}"
      end
      _, err, status = Open3.capture3("git", "config", "core.hooksPath", @dir, chdir: @root)
      raise Error, "git config core.hooksPath failed: #{err.strip}" unless status.success?
      @out.puts "set core.hooksPath=#{@dir} (other clones: git config core.hooksPath #{@dir})"
    end

    def git_hook_script(name)
      <<~SH
        #!/usr/bin/env bash
        #{MARKER}
        # Blocks `git #{name.sub("pre-", "")}` while any strip fails. Bypass with RUMBLE_SKIP=1.
        [ -n "$RUMBLE_SKIP" ] && exit 0
        cd "$(git rev-parse --show-toplevel)" || exit 1
        exec #{rumble_cmd} -q
      SH
    end

    def install_claude_hook
      path = File.join(@root, ".claude", "settings.json")
      FileUtils.mkdir_p(File.dirname(path))
      settings = File.exist?(path) ? JSON.parse(File.read(path)) : {}
      command = rumble_cmd == "rumble" ? "rumble gate" : "\"$CLAUDE_PROJECT_DIR\"/#{rumble_cmd} gate"
      entries = ((settings["hooks"] ||= {})["PreToolUse"] ||= [])
      if entries.any? { |e| Array(e["hooks"]).any? { |h| h["command"].to_s.end_with?("rumble gate") } }
        @out.puts ".claude/settings.json already has the rumble gate"
        return
      end
      entries << { "matcher" => "Bash", "hooks" => [{ "type" => "command", "command" => command }] }
      File.write(path, JSON.pretty_generate(settings) + "\n")
      @out.puts "added PreToolUse gate to .claude/settings.json"
    end
  end
end
