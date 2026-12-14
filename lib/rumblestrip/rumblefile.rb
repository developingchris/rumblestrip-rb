module Rumblestrip
  # Evaluates a Rumblefile and collects its strips.
  #
  #   strip "name", team: "@org/team" do ... end
  #   team "@org/team" do strip("name") { ... } end
  #   import "rumble/*.rumble"
  class Rumblefile
    attr_reader :strips, :helper_modules

    def self.load(path)
      raise Error, "no Rumblefile at #{path}" unless File.file?(path)
      new.tap { |rf| rf.send(:evaluate, path) }
    end

    def initialize
      @strips = []
      @helper_modules = []
      @current_team = nil
      @current_dir = Dir.pwd
      @loaded = {}
    end

    # Evaluates other Rumblefiles as part of this one. Paths and globs are relative
    # to the file doing the import. Inside a `team` block, imported strips get that team.
    # A file is only evaluated once per team, so overlapping globs and cycles are safe.
    def import(*patterns)
      patterns.flatten.each do |pattern|
        paths = matching_files(pattern)
        raise Error, "import #{pattern.inspect} matched no files (from #{@current_dir})" if paths.empty?
        paths.each { |path| evaluate(path) }
      end
    end

    def strip(name, team: @current_team, &block)
      raise Error, "strip #{name.inspect} needs a block" unless block
      @strips << Strip.new(name: name, team: team, block: block, source_line: block.source_location&.last)
    end

    # Methods defined here are available inside every strip.
    def helpers(&block)
      @helper_modules << Module.new(&block)
    end

    def team(name)
      prev, @current_team = @current_team, name
      yield
    ensure
      @current_team = prev
    end

    private

    def matching_files(pattern)
      literal = File.expand_path(pattern, @current_dir)
      return [literal] if File.file?(literal)
      Dir.glob(pattern, base: @current_dir).sort
         .map { |match| File.expand_path(match, @current_dir) }
         .select { |path| File.file?(path) }
    end

    def evaluate(path)
      key = [File.realpath(path), @current_team]
      return if @loaded[key]
      @loaded[key] = true
      begin
        prev, @current_dir = @current_dir, File.dirname(File.expand_path(path))
        instance_eval(File.read(path), path, 1)
      ensure
        @current_dir = prev
      end
    end
  end
end
