class ApplicationController < ActionController::Base
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  before_action :require_password

  private

  # Every search costs quota, so nobody gets in without the password. Only a developer's own computer may do without.
  def require_password
    password = Rails.configuration.x.password
    return if password.nil? && Rails.env.local?
    return render(plain: "ยังไม่ได้ตั้ง RADAR_PASSWORD", status: :service_unavailable) if password.nil?

    authenticate_or_request_with_http_basic("Radar") do |_name, given|
      ActiveSupport::SecurityUtils.secure_compare(given, password)
    end
  end
end
