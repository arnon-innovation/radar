# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "tmpdir"

module TravelRadar
  # Keeps JSON on disk. A cache that cannot be written only costs another download.
  class FileCache
    def self.default_dir(env = ENV)
      base = env["XDG_CACHE_HOME"].to_s
      base = File.join(env["HOME"], ".cache") if base.empty? && !env["HOME"].to_s.empty?
      File.join(base.empty? ? Dir.tmpdir : base, "travel_radar")
    end

    def initialize(dir)
      @dir = dir
    end

    # Returns the copy younger than max_age seconds, or else the block's value. When the block fails with a
    # ProviderError, an older copy is better than nothing.
    def fetch(key, max_age:)
      path = File.join(@dir, "#{Digest::SHA256.hexdigest(key)[0, 32]}.json")
      saved = read(path)
      return saved if saved && Time.now - File.mtime(path) < max_age

      begin
        yield.tap { |value| write(path, value) }
      rescue ProviderError
        saved || raise
      end
    end

    private

    def read(path)
      JSON.parse(File.read(path, encoding: "UTF-8"), symbolize_names: true)
    rescue SystemCallError, JSON::ParserError
      nil
    end

    # Written aside and renamed, so that another process never reads half a file.
    def write(path, value)
      FileUtils.mkdir_p(@dir)
      temporary = "#{path}.#{Process.pid}.#{Thread.current.object_id}"
      File.write(temporary, JSON.generate(value))
      File.rename(temporary, path)
    rescue SystemCallError
      nil
    end
  end
end
