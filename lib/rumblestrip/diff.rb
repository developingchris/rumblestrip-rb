require "open3"

module Rumblestrip
  # What changed in a single file relative to the base.
  class FileDiff
    Line = Struct.new(:number, :text)

    attr_reader :path, :status, :old_path, :added_lines, :removed_lines

    def initialize(path:, status:, old_path: nil)
      @path, @status, @old_path = path, status, old_path
      @added_lines = []
      @removed_lines = []
    end

    def added_text   = added_lines.map(&:text).join("\n")
    def removed_text = removed_lines.map(&:text).join("\n")

    # Did any added/removed line match?
    def added?(pattern)   = added_lines.any? { |l| pattern === l.text }
    def removed?(pattern) = removed_lines.any? { |l| pattern === l.text }
  end

  # Interrogates git for the changes between a base and the working tree
  # (committed + uncommitted + untracked).
  class Diff
    STATUS = { "A" => :added, "M" => :modified, "D" => :deleted, "R" => :renamed, "C" => :added, "T" => :modified }.freeze

    attr_reader :root, :base, :merge_base

    def initialize(root: Dir.pwd, base: nil)
      @root = git("rev-parse", "--show-toplevel").strip
      @base = base || ENV["RUMBLE_BASE"] || detect_base
      @merge_base = git("merge-base", @base, "HEAD").strip
    end

    def files
      @files ||= load_files
    end

    def [](path) = files[path]

    def paths(*statuses)
      statuses = statuses.flatten
      files.values.select { |f| statuses.empty? || statuses.include?(f.status) }.map(&:path)
    end

    def read(path)
      full = File.join(root, path)
      File.file?(full) ? File.read(full) : nil
    end

    def read_base(path)
      out, _err, st = Open3.capture3("git", "show", "#{merge_base}:#{path}", chdir: root)
      st.success? ? out : nil
    end

    private

    def detect_base
      head = Open3.capture3("git", "symbolic-ref", "--short", "refs/remotes/origin/HEAD", chdir: Dir.pwd)
      return head[0].strip if head[2].success? && !head[0].strip.empty?
      %w[origin/main origin/master main master].find do |ref|
        Open3.capture3("git", "rev-parse", "--verify", "--quiet", ref, chdir: Dir.pwd)[2].success?
      end or raise Error, "could not detect a base branch; pass --base"
    end

    def git(*args)
      out, err, st = Open3.capture3("git", "-c", "core.quotepath=false", *args, chdir: @root || Dir.pwd)
      raise Error, "git #{args.join(' ')} failed: #{err.strip}" unless st.success?
      out
    end

    def load_files
      result = {}
      git("diff", "--name-status", "-M", merge_base).each_line do |line|
        code, a, b = line.chomp.split("\t")
        status = STATUS.fetch(code[0], :modified)
        path = b || a
        result[path] = FileDiff.new(path: path, status: status, old_path: (a if b))
      end
      parse_patch(git("diff", "--unified=0", "--no-color", "--no-ext-diff", "-M", merge_base), result)

      git("ls-files", "--others", "--exclude-standard").each_line do |l|
        path = l.chomp
        fd = FileDiff.new(path: path, status: :added)
        text = read(path)
        text&.valid_encoding? && text.each_line.with_index(1) { |t, n| fd.added_lines << FileDiff::Line.new(n, t.chomp) }
        result[path] = fd
      end
      result
    end

    def parse_patch(patch, result)
      current = nil
      old_n = new_n = 0
      patch.each_line do |raw|
        line = raw.chomp
        case line
        when /\Adiff --git /
          current = nil
        when %r{\A\+\+\+ b/(.+)}
          current = result[$1]
        when /\A@@ -(\d+)(?:,\d+)? \+(\d+)/
          old_n, new_n = $1.to_i, $2.to_i
        when /\A\+(?!\+\+ )/, /\A\+\+\+\z/
          current&.added_lines&.push(FileDiff::Line.new(new_n, line[1..]))
          new_n += 1
        when /\A-(?!-- )/
          current&.removed_lines&.push(FileDiff::Line.new(old_n, line[1..]))
          old_n += 1
        end
      end
      # deleted files have "+++ /dev/null"; attribute their removals via "--- a/path"
      attribute_deletions(patch, result)
    end

    def attribute_deletions(patch, result)
      result.each_value.select { |f| f.status == :deleted }.each do |fd|
        text = read_base(fd.path) or next
        text.each_line.with_index(1) { |t, n| fd.removed_lines << FileDiff::Line.new(n, t.chomp) } if fd.removed_lines.empty?
      end
    end
  end
end
