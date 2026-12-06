module Rumblestrip
  # The object a Strip block is evaluated against (self inside the block).
  # When the strip has a team, every file list is limited to files that
  # CODEOWNERS assigns to that team.
  class Context
    attr_reader :findings

    def initialize(strip:, diff:, codeowners:)
      @strip, @diff, @codeowners = strip, diff, codeowners
      @findings = []
    end

    # --- what changed -------------------------------------------------
    def changed_files  = in_scope(@diff.paths - @diff.paths(:deleted))
    def added_files    = in_scope(@diff.paths(:added))
    def modified_files = in_scope(@diff.paths(:modified))
    def deleted_files  = in_scope(@diff.paths(:deleted))
    def renamed_files  = in_scope(@diff.paths(:renamed))

    # Changed (non-deleted, in-scope) files matching any glob.
    def changed(*globs) = matching(changed_files, globs)
    def added(*globs)   = matching(added_files, globs)
    def deleted(*globs) = matching(deleted_files, globs)
    def changed?(*globs) = !changed(*globs).empty?

    # --- inspecting ---------------------------------------------------
    def diff(path) = @diff[path] || FileDiff.new(path: path, status: :unchanged)
    def content(path) = @diff.read(path)
    def base_content(path) = @diff.read_base(path)
    def exists?(path) = File.exist?(File.join(@diff.root, path))
    def repo_files(*globs) = globs.flat_map { |g| Dir.glob(g, base: @diff.root) }.sort.uniq
    def owners(path) = @codeowners ? @codeowners.owners_for(path) : []

    # --- reporting ----------------------------------------------------
    def fail(message, file: nil, line: nil) = report(:fail, message, file, line)
    def warn(message, file: nil, line: nil) = report(:warn, message, file, line)
    def message(message, file: nil, line: nil) = report(:message, message, file, line)

    private

    def report(severity, text, file, line)
      @findings << Finding.new(severity: severity, message: text, strip: @strip.name,
                               team: @strip.team, file: file, line: line)
      nil
    end

    def in_scope(paths)
      return paths unless @strip.team
      paths.select { |p| owners(p).include?(@strip.team) }
    end

    def matching(paths, globs)
      globs = globs.flatten
      paths.select { |p| globs.any? { |g| File.fnmatch?(g, p, File::FNM_PATHNAME | File::FNM_EXTGLOB) } }
    end
  end
end
