# The two pages of a search. The controller gives #search_class.
module Searching
  # The page comes at once; the frame in it then asks for #results, which can take 25 seconds.
  def index
    @search = search_class.new(search_params)
    @submitted = params.key?(search_class.attribute_names.first)
    @search.attributes = @search.to_params if @submitted && @search.valid?
  rescue TravelRadar::ProviderError
    @submitted = false
    flash.now[:alert] = "โหลดรายชื่อสนามบินไม่ได้ ลองใหม่อีกครั้ง"
  end

  def results = answer(search_class)

  private

  # Runs a search and shows its offers in the frame that asked.
  def answer(kind)
    # The header can only be sent by our own page, so a link elsewhere cannot make a colleague spend quota.
    return redirect_to({ action: :index, params: search_params }) unless turbo_frame_request?

    @search = kind.new(params.permit(*kind.attribute_names))
    return render_problem(@search.errors[:base].first || "ข้อมูลค้นหาไม่ถูกต้อง ลองค้นใหม่") if @search.invalid?

    @outcome = @search.outcome
  rescue LiveSearch::LimitReached
    render_problem("ใช้โควตาค้นหาของเดือนนี้ครบแล้ว")
  rescue TravelRadar::ConfigurationError
    render_problem("ยังไม่ได้ตั้งคีย์ของแพลตฟอร์มค้นหา")
  rescue TravelRadar::ProviderError
    render_problem("โหลดรายชื่อสนามบินไม่ได้ ลองใหม่อีกครั้ง")
  end

  def search_params = params.permit(*search_class.attribute_names)

  def render_problem(message) = render("searches/problem", locals: { message: message })
end
