# frozen_string_literal: true

module TravelRadar
  class Error < StandardError; end

  # Raised: no provider can run this kind of search.
  class ConfigurationError < Error; end

  # Raised: the search itself makes no sense.
  class InvalidQuery < Error; end

  # Collected in Results#errors, so one platform going down does not lose the others.
  class ProviderError < Error; end
  class AuthenticationError < ProviderError; end
  class RateLimitError < ProviderError; end
  class TimeoutError < ProviderError; end
end
