# frozen_string_literal: true

module TravelRadar
  # The offers of one search, cheapest first, and what happened on each platform.
  class Results
    include Enumerable

    # The same flights, or the same hotel, as sold by one or more platforms. Cheapest offer first.
    Group = Data.define(:offers) do
      include Serializable

      def best = offers.first
      def providers = offers.map(&:provider).uniq
    end

    # statuses: { duffel: :ok, liteapi: :failed, serpapi: :skipped }
    # errors:   { liteapi: #<TravelRadar::TimeoutError> }      skipped: { serpapi: "searches one room at a time" }
    attr_reader :offers, :statuses, :errors, :skipped, :currency

    def initialize(offers:, statuses:, errors:, skipped:, currency:)
      # Offers that cannot be compared (another currency, no exchange) go last instead of being ranked wrongly.
      @offers = offers.sort_by.with_index do |offer, index|
        comparable = offer.comparable_price
        [comparable ? 0 : 1, comparable ? comparable.amount : offer.price.amount, index]
      end
      @statuses = statuses
      @errors = errors
      @skipped = skipped
      @currency = currency
    end

    def each(&) = offers.each(&)
    def size = offers.size
    def empty? = offers.empty?

    # nil when no offer can be compared in the searched currency.
    def cheapest = offers.find(&:comparable_price)

    # Flights only.
    def fastest = offers.select(&:duration_minutes).min_by(&:duration_minutes)

    def groups
      offers.group_by { |offer| offer.match_key || offer.object_id }.values.map { |list| Group.new(offers: list) }
    end

    # False when a platform failed, so a cheaper offer may be missing.
    def complete? = errors.empty?

    # True when no platform answered: an empty result then does not mean "nothing available".
    def failed? = errors.any? && statuses.values.none?(:ok)

    def to_h
      { currency: currency, offers: Serializable.dump(offers), statuses: statuses,
        errors: errors.transform_values(&:message), skipped: skipped }
    end

    def as_json(*) = to_h
    def to_json(*args) = to_h.to_json(*args)
  end
end
