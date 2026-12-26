class FlightsController < ApplicationController
  FIELDS = %i[from to depart_on return_on adults cabin].freeze

  # The page comes at once; the frame in it then asks for #results, which can take 25 seconds.
  def index
    @search = FlightSearch.new(search_params)
    @submitted = params.key?(:from)
    @search.attributes = @search.to_params if @submitted && @search.valid?
  rescue TravelRadar::ProviderError
    @submitted = false
    flash.now[:alert] = "โหลดรายชื่อสนามบินไม่ได้ ลองใหม่อีกครั้ง"
  end

  def results
    # The header can only be sent by our own page, so a link elsewhere cannot make a colleague spend quota.
    return redirect_to(flights_path(search_params)) unless turbo_frame_request?

    @search = FlightSearch.new(search_params)
    return render_problem("ข้อมูลค้นหาไม่ถูกต้อง ลองค้นใหม่") if @search.invalid?

    @outcome = @search.outcome
  rescue LiveSearch::LimitReached
    render_problem("ใช้โควตาค้นหาของเดือนนี้ครบแล้ว")
  rescue TravelRadar::ConfigurationError
    render_problem("ยังไม่ได้ตั้งคีย์ของแพลตฟอร์มค้นหา")
  rescue TravelRadar::ProviderError
    render_problem("โหลดรายชื่อสนามบินไม่ได้ ลองใหม่อีกครั้ง")
  end

  private

  def search_params = params.permit(*FIELDS)

  def render_problem(message) = render("problem", locals: { message: message })
end
