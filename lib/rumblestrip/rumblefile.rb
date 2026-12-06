module Rumblestrip
  # Evaluates a Rumblefile and collects its strips.
  #
  #   strip "name", team: "@org/team" do ... end
  #   team "@org/team" do strip("name") { ... } end
  class Rumblefile
    attr_reader :strips, :helper_modules

    def self.load(path)
      raise Error, "no Rumblefile at #{path}" unless File.file?(path)
      rf = new
      rf.instance_eval(File.read(path), path, 1)
      rf
    end

    def initialize
      @strips = []
      @helper_modules = []
      @current_team = nil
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
  end
end
