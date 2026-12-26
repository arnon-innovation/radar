# One row for each search that was sent to the platforms, to stay within the monthly quota.
class LiveSearch < ApplicationRecord
  LimitReached = Class.new(StandardError)

  def self.remaining = [ Rails.configuration.x.monthly_searches - where(created_at: Time.current.all_month).count, 0 ].max

  # Counted before the search: one that fails on the way may still have been charged.
  def self.spend!
    transaction do
      raise LimitReached if remaining.zero?

      create!
    end
  end
end
