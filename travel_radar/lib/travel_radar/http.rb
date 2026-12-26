# frozen_string_literal: true

require "json"
require "net/http"
require "openssl"
require "uri"

module TravelRadar
  # JSON over Net::HTTP. Error messages never hold the URL: some platforms take the key as a query parameter.
  class HTTP
    NETWORK_ERRORS = [SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError, Net::ProtocolError].freeze

    def initialize(timeout:)
      @timeout = timeout
    end

    def get(url, params: {}, headers: {})
      uri = build(url, params)
      parse(request(uri, Net::HTTP::Get.new(uri, headers)))
    end

    # For the lists that are not JSON.
    def get_text(url)
      uri = URI(url)
      response = request(uri, Net::HTTP::Get.new(uri), accept: "*/*")
      raise ProviderError, "HTTP #{response.code}" unless response.is_a?(Net::HTTPOK)

      response.body.force_encoding(Encoding::UTF_8)
    end

    def post(url, body:, params: {}, headers: {})
      uri = build(url, params)
      request = Net::HTTP::Post.new(uri, headers.merge("Content-Type" => "application/json"))
      request.body = JSON.generate(body)
      parse(request(uri, request))
    end

    private

    def build(url, params)
      URI(url).tap { |uri| uri.query = URI.encode_www_form(params.compact) unless params.empty? }
    end

    def request(uri, request, accept: "application/json")
      request["Accept"] = accept
      request["User-Agent"] = "travel_radar/#{VERSION}"
      Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: @timeout,
                                          read_timeout: @timeout, max_retries: 0) { |h| h.request(request) }
    rescue Timeout::Error
      raise TimeoutError, "no answer within #{@timeout}s"
    rescue *NETWORK_ERRORS => e
      raise ProviderError, "connection failed (#{e.class})"
    end

    # nil when the platform answers with no content.
    def parse(response)
      status = response.code.to_i
      json = parse_json(response.body, status)
      return json if (200..299).cover?(status)

      message = ["HTTP #{status}", error_message(json)].compact.join(": ")
      raise AuthenticationError, message if [401, 403].include?(status)
      raise RateLimitError, message if status == 429

      raise ProviderError, message
    end

    def parse_json(body, status)
      JSON.parse(body) unless body.to_s.strip.empty?
    rescue JSON::ParserError
      raise ProviderError, "answer is not JSON" if (200..299).cover?(status)
    end

    def error_message(json)
      return unless json.is_a?(Hash)

      error = json["errors"].is_a?(Array) ? json["errors"].first : json["error"] || json["message"]
      error = error["description"] || error["message"] || error["title"] if error.is_a?(Hash)
      error&.to_s&.slice(0, 200)
    end
  end
end
