require_relative "boot"

require "rails"
# Pick the frameworks you want:
require "active_model/railtie"
# require "active_job/railtie"
require "active_record/railtie"
# require "active_storage/engine"
require "action_controller/railtie"
# require "action_mailer/railtie"
# require "action_mailbox/engine"
# require "action_text/engine"
require "action_view/railtie"
# require "action_cable/engine"
require "rails/test_unit/railtie"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module RadarWeb
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])

    config.time_zone = "Bangkok"
    config.i18n.default_locale = :th

    # On disk, so that a restart does not spend quota on searches made a few minutes ago.
    config.cache_store = :file_store, Rails.root.join("tmp/cache/searches")

    # The team shares one password. Without it, production refuses every request.
    config.x.password = ENV["RADAR_PASSWORD"].presence
    # Stop before the plan is used up: the free SerpApi plan has 250 searches a month.
    config.x.monthly_searches = Integer(ENV.fetch("RADAR_MONTHLY_SEARCHES", 240))

    # Don't generate system test files.
    config.generators.system_tests = nil
  end
end
