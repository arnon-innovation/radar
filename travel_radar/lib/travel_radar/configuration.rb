# frozen_string_literal: true

module TravelRadar
  class Configuration
    # Seconds the whole search may take. Platforms that have not answered by then are reported as timed out.
    attr_accessor :timeout

    # Optional ->(amount, from, to) { converted amount or nil }, to compare prices quoted in other currencies.
    attr_accessor :exchange

    # Where the open data lists are kept.
    attr_accessor :cache_dir

    # Optional, such as "th": also find airports by their names in this language.
    attr_accessor :language

    def initialize(env: ENV)
      @env = env
      @cache_dir = FileCache.default_dir(env)
      @timeout = 25
      @options = {}
    end

    # config.provider :duffel, api_key: "..."      config.provider :serpapi, enabled: false
    def provider(name, **options)
      TravelRadar.providers.fetch(name) { raise ConfigurationError, "unknown provider: #{name}" }
      @options[name] = (@options[name] || {}).merge(options)
    end

    # The providers that have a key, from the configuration or else from the environment.
    def active_providers
      TravelRadar.providers.filter_map do |name, klass|
        options = { api_key: klass.env_key && @env[klass.env_key] }.merge(@options[name] || {})
        next if options.delete(:enabled) == false || options[:api_key].to_s.empty?

        klass.new(name: name, timeout: timeout, **options)
      end
    end

    # Keeps the keys out of logs and consoles.
    def inspect = "#<#{self.class} timeout=#{timeout} configured=#{@options.keys}>"
  end
end
