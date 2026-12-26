# frozen_string_literal: true

module TravelRadar
  # Base class of every platform. A subclass implements #flights(query) and/or #hotels(query), returning
  # an array of offers, and may refuse a search it cannot answer correctly with #skip!.
  class Provider
    Skipped = Class.new(StandardError)

    class << self
      # Environment variable that holds the key when none is configured.
      def env_key(name = nil) = name ? @env_key = name : @env_key
    end

    attr_reader :name

    def initialize(name:, api_key:, timeout:, base_url: nil, http: HTTP.new(timeout: timeout), **options)
      @name = name
      @api_key = api_key
      @timeout = timeout
      @base_url = base_url || self.class::BASE_URL
      @http = http
      @options = options
    end

    def supports?(kind) = respond_to?(kind)

    def redact(message) = message.to_s.gsub(@api_key, "[key]")

    def inspect = "#<#{self.class} #{name}>"

    private

    attr_reader :http, :api_key, :options

    def url(path) = "#{@base_url}#{path}"
    def skip!(reason) = raise(Skipped, reason)

    # "2027-02-01 10:10" and "2027-02-01T10:10:00+07:00" both become "2027-02-01T10:10".
    def local_time(value) = value&.slice(0, 16)&.tr(" ", "T")
  end
end
