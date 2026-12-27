# frozen_string_literal: true

module TravelRadar
  # Runs one search on every platform at the same time.
  class Search
    def initialize(configuration)
      @configuration = configuration
      @providers = configuration.active_providers
    end

    def flights(query)
      run(:flights, query) { |offer| query.max_stops.nil? || offer.stops <= query.max_stops }
    end

    def hotels(query) = run(:hotels, query)

    private

    def run(kind, query, &keep)
      providers = @providers.select { |provider| provider.supports?(kind) }
      raise ConfigurationError, "no provider for #{kind}: set the key of at least one" if providers.empty?

      answers = ask(providers, kind, query)
      offers = answers.values.grep(Array).flatten
      offers = offers.select(&keep) if keep
      Results.new(offers: offers.map { |offer| with_comparable_price(offer, query.currency) },
                  statuses: answers.transform_values { |answer| status(answer) },
                  errors: answers.select { |_, answer| answer.is_a?(ProviderError) },
                  skipped: answers.select { |_, answer| answer.is_a?(Provider::Skipped) }.transform_values(&:message),
                  currency: query.currency)
    end

    # { name => offers, ProviderError or Skipped }
    def ask(providers, kind, query)
      deadline = now + @configuration.timeout
      threads = providers.to_h { |provider| [provider.name, Thread.new { answer(provider, kind, query) }] }
      threads.transform_values do |thread|
        next thread.value if thread.join([deadline - now, 0].max)

        thread.kill
        TimeoutError.new("no answer within #{@configuration.timeout}s")
      end
    end

    def answer(provider, kind, query)
      if kind == :hotels && query.hotel_ids.any? && !query.hotel_ids.key?(provider.name)
        raise Provider::Skipped, "has no id for this hotel"
      end
      if kind == :flights && query.outbound && query.outbound.provider != provider.name
        raise Provider::Skipped, "did not offer this outbound flight"
      end

      provider.public_send(kind, query)
    rescue Provider::Skipped => e
      e
    rescue ProviderError => e
      e.class.new(provider.redact(e.message))
    rescue StandardError => e
      # Most likely the platform changed its format. The other platforms must still answer.
      ProviderError.new("answer not understood (#{e.class})")
    end

    def status(answer)
      case answer
      when Array then :ok
      when Provider::Skipped then :skipped
      else :failed
      end
    end

    def with_comparable_price(offer, currency)
      price = offer.price
      return offer.with(comparable_price: price) if price.currency == currency

      amount = @configuration.exchange&.call(price.amount, price.currency, currency)
      amount ? offer.with(comparable_price: Money.of(amount, currency)) : offer
    end

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
