require "test_helper"

class FlightsTest < ActionDispatch::IntegrationTest
  FRAME = { "Turbo-Frame" => "results" }.freeze

  setup { travel_to Time.zone.local(2027, 1, 5, 12) }

  def search(**changes) = { from: "BKK", to: "NRT", depart_on: "2027-02-10", adults: 1, cabin: "economy", **changes }.compact

  def results(**changes)
    get flights_results_path(search(**changes)), headers: FRAME
    assert_response :success
  end

  test "the empty form searches nothing" do
    get root_path

    assert_response :success
    assert_select "form.search"
    assert_select "turbo-frame", 0
    assert_select ".error", text: /./, count: 0
  end

  test "Thai names are understood, shown back and handed to the results frame, without searching yet" do
    get flights_path(search(from: "กรุงเทพ", to: "โตเกียว", return_on: ""))

    assert_select "input[name=from][value=?]", "สุวรรณภูมิ (BKK)"
    assert_select "input[name=to][value=?]", "นาริตะ (NRT)"
    frame = css_select("turbo-frame#results").first
    assert_equal({ "from" => "สุวรรณภูมิ (BKK)", "to" => "นาริตะ (NRT)", "depart_on" => "2027-02-10", "adults" => "1", "cabin" => "economy" },
                 Rack::Utils.parse_query(URI(frame["src"]).query))
    assert_empty FakePlatform.queries
  end

  test "impossible searches are explained and never sent" do
    { { from: "" } => "ใส่ต้นทาง", { to: "Atlantis" } => "ไม่พบสนามบิน “Atlantis”", { to: "สุวรรณภูมิ (BKK)" } => "ปลายทางต้องไม่ใช่สนามบินเดียวกับต้นทาง",
      { depart_on: "" } => "ใส่วันไป", { depart_on: "tomorrow" } => "ใส่วันไป", { depart_on: "2027-01-04" } => "วันไปผ่านมาแล้ว",
      { depart_on: "2028-02-10" } => "ค้นล่วงหน้าได้ไม่เกิน 11 เดือน", { return_on: "2027-02-09" } => "วันกลับต้องไม่ก่อนวันไป",
      { adults: 10 } => "ผู้โดยสารต้องเป็น 1 ถึง 9 คน", { cabin: "roof" } => "ไม่มีชั้นโดยสารนี้" }.each do |change, message|
      get flights_path(search(**change))
      assert_select ".error", text: message
      assert_select "turbo-frame", 0
      results(**change)
      assert_select ".notice", text: /ไม่ถูกต้อง/
    end
    assert_empty FakePlatform.queries
    assert_equal 0, LiveSearch.count
  end

  test "strange parameters do no harm" do
    get flights_path(from: { a: 1 }, to: [ "NRT" ], depart_on: "2027-02-10")
    assert_response :success
    get flights_path(search(from: "<script>alert(1)</script>x"))
    assert_select "script", text: /alert/, count: 0
  end

  test "offers are listed cheapest first with their details" do
    via = leg(segment(to: "PUS", number: "LJ558", departs: "2027-02-10T23:50"),
              segment(from: "PUS", number: "LJ719", arrives: "2027-02-11T12:00", operating_airline: "Air Japan"), minutes: 550)
    FakePlatform.answer = ->(_) { [ offer(price: "10955.50", legs: [ via ]), offer ] }
    results

    assert_equal [ "฿7,933", "฿10,955.50" ], css_select(".price > strong").map(&:text)
    assert_select ".offer:first-child .times", text: /10:05 BKK – 18:00 NRT.*พ\. 10 ก\.พ\. 2027 · 5 ชม\. 55 นาที · บินตรง/m
    assert_select ".offer:last-child .times", text: /\+1 วัน.*ต่อ 1 ครั้ง ที่ PUS/m
    assert_select ".offer:last-child .airline", text: /บินโดย Air Japan/
    assert_equal [ "direct", nil ], css_select(".offer").map { |item| item["data-tags"] }
    assert_select ".offer:first-child a[href='https://example.com/book'][rel~=noopener]"
    query = FakePlatform.queries.first
    assert_equal [ "BKK", "NRT", Date.new(2027, 2, 10), nil, 1, :economy, "THB" ],
                 [ query.from, query.to, query.depart_on, query.return_on, query.adults, query.cabin, query.currency ]
  end

  test "children are sent by age and shown back" do
    get flights_path(search(children: " ๕,8  1 "))
    assert_select "input[name=children][value=?]", "5, 8, 1"
    assert_equal "5, 8, 1", Rack::Utils.parse_query(URI(css_select("turbo-frame#results").first["src"]).query)["children"]
    results(children: "5, 8, 1")
    results(children: "")
    assert_equal [ [ 5, 8, 1 ], [] ], FakePlatform.queries.map(&:children_ages)
  end

  test "impossible children are explained and never sent" do
    { "2 คน" => /ใส่อายุ 0 ถึง 17/, "18" => /ใส่อายุ 0 ถึง 17/, "-1" => /ใส่อายุ/, "5.5" => /ใส่อายุ/, "1, 0" => /ไม่เกินจำนวนผู้ใหญ่/,
      ([ 5 ] * 9).join(",") => /ไม่เกิน 9 คน/ }.each do |children, message|
      get flights_path(search(children: children))
      assert_select "#children_error", text: message
      results(children: children)
      assert_select ".notice", text: /ไม่ถูกต้อง/
    end
    assert_empty FakePlatform.queries
  end

  ROUND_TRIP = { return_on: "2027-02-17" }.freeze

  def back(price:, number: "VZ833", **more)
    offer(price: price, legs: [ leg(segment), leg(segment(from: "NRT", to: "BKK", number: number, departs: "2027-02-17T19:00", arrives: "2027-02-18T00:10")) ], **more)
  end

  def returns(outbound: "tok+/=", **changes)
    get flights_returns_path(search(outbound: outbound, **ROUND_TRIP, **changes)), headers: { "Turbo-Frame" => "returns_1" }
    assert_response :success
  end

  test "an offer without its return flight has a button to choose one, in a frame of its own, without searching yet" do
    FakePlatform.answer = ->(_) { [ offer(missing_return: true, id: "tok+/="), offer(price: 9000, missing_return: true), back(price: 9500) ] }
    results(children: "5", **ROUND_TRIP)

    assert_select ".offer turbo-frame", 1
    link = URI(css_select(".offer turbo-frame[id^=returns_]:not([target]) a.compare").first["href"])
    assert_equal "/flights/returns", link.path
    assert_equal [ "tok+/=", "5", "2027-02-17" ], Rack::Utils.parse_query(link.query).values_at("outbound", "children", "return_on")
    assert_equal 1, FakePlatform.queries.size
  end

  test "the return flights are listed with the price of the whole trip, and asked for once" do
    FakePlatform.answer = lambda do |query|
      next [ offer(missing_return: true, id: "tok+/=") ] unless query.outbound

      [ back(price: 9100), back(price: 8800, number: "VZ835") ] + (1..9).map { |n| back(price: 9200 + n, number: "XX#{n}") }
    end
    results(**ROUND_TRIP)
    2.times { returns }

    assert_equal [ "฿8,800", "฿9,100" ], css_select("turbo-frame#returns_1 > .returns strong").map(&:text).grep(/฿/).first(2)
    assert_select ".returns li:first-child .times", text: /19:00 NRT – 00:10 BKK.*\+1 วัน/m
    assert_select "turbo-frame#returns_1 > .returns li", 8
    assert_select "details li", 3
    assert_equal [ nil, "tok+/=" ], FakePlatform.queries.map { |query| query.outbound&.id }
    assert_equal 2, LiveSearch.count
  end

  test "return flights need an outbound flight that was found just now" do
    returns
    assert_select "turbo-frame#returns_1 .notice", text: /เก่าแล้ว/
    FakePlatform.answer = ->(_) { [ offer(missing_return: true, id: "tok+/="), back(price: 1, id: "whole") ] }
    results(**ROUND_TRIP)
    [ { outbound: "other" }, { outbound: "whole" }, { outbound: "" }, { adults: 2 } ].each do |change|
      returns(**change)
      assert_select ".notice", text: /เก่าแล้ว/
    end
    travel 31.minutes
    returns
    assert_select ".notice", text: /เก่าแล้ว/
    get flights_returns_path(search(outbound: "tok+/=", **ROUND_TRIP))
    assert_redirected_to flights_path(search(**ROUND_TRIP))
    assert_equal 1, FakePlatform.queries.size
  end

  test "no return flight, a failure and a spent quota are explained in the frame that asked" do
    FakePlatform.answer = ->(query) { query.outbound ? [] : [ offer(missing_return: true, id: "tok+/=") ] }
    results(**ROUND_TRIP)
    with_config(monthly_searches: 1) do
      returns
      assert_select "turbo-frame#returns_1 .notice", text: /โควตาค้นหาของเดือนนี้ครบแล้ว/
    end
    returns
    assert_select "turbo-frame#returns_1 .hint", text: /ไม่พบเที่ยวกลับ/
    results(adults: 2, **ROUND_TRIP)
    FakePlatform.answer = ->(_) { raise TravelRadar::RateLimitError, "test-key" }
    returns(adults: 2)
    assert_select "turbo-frame#returns_1 .hint", text: /โควตาหมด/
  end

  test "the same flight on two platforms is one offer with both prices" do
    FakePlatform.answer = ->(_) { [ offer, offer(price: 8100, provider: :duffel) ] }
    results

    assert_select ".offer", 1
    assert_select ".price span", text: "Duffel ฿8,100"
  end

  test "doubtful offers are marked and unsafe links left out" do
    FakePlatform.answer = lambda do |_|
      [ offer(mode: :test, estimated: true, missing_return: true, booking_url: "javascript:alert(1)") ]
    end
    results(return_on: "2027-02-17")

    assert_equal [ "ข้อมูลทดสอบ", "โดยประมาณ" ], css_select(".tag").map(&:text)
    assert_select ".offer a", 0
    assert_select ".hint", text: /แสดงเที่ยวไปก่อน/
  end

  test "the same search is answered from the cache for half an hour" do
    2.times { results }
    results(from: "กรุงเทพฯ")
    assert_equal 1, FakePlatform.queries.size
    assert_equal 1, LiveSearch.count

    travel 31.minutes
    results
    assert_equal 2, FakePlatform.queries.size
  end

  test "nothing is sent once the monthly quota is used, until the next month" do
    with_config(monthly_searches: 1) do
      results
      results(adults: 2)
      assert_select ".notice", text: /โควตาค้นหาของเดือนนี้ครบแล้ว/
      results # still cached
      assert_select ".offer", 1
      assert_equal 1, FakePlatform.queries.size

      travel_to Time.zone.local(2027, 2, 1, 0, 1)
      results(adults: 2)
      assert_select ".offer", 1
    end
  end

  test "a failed search says why, hides the key and is not kept" do
    { TravelRadar::RateLimitError => /โควตาหมด/, TravelRadar::AuthenticationError => /คีย์ใช้ไม่ได้/,
      TravelRadar::TimeoutError => /ตอบช้า/, TravelRadar::ProviderError => /ตอบผิดพลาด/ }.each do |error, message|
      FakePlatform.answer = ->(_) { raise error, "test-key" }
      results
      assert_select ".notice", text: message
      assert_no_match "test-key", response.body
    end
    FakePlatform.answer = ->(_) { [] }
    results
    assert_select ".notice", text: "ไม่พบเที่ยวบินในวันที่เลือก"
  end

  test "without any key it says so" do
    TravelRadar.configure { |config| config.provider :fake, enabled: false }
    results
    assert_select ".notice", text: /ยังไม่ได้ตั้งคีย์/
  end

  test "a missing airport list is reported" do
    TravelRadar.directory.down = true
    get flights_path(search)
    assert_select ".notice", text: /โหลดรายชื่อสนามบินไม่ได้/
    results
    assert_select ".notice", text: /โหลดรายชื่อสนามบินไม่ได้/
    get airports_path(q: "bkk")
    assert_response :bad_gateway
  end

  test "a plain link to the results spends nothing" do
    get flights_results_path(search)
    assert_redirected_to flights_path(search)
    assert_empty FakePlatform.queries
  end

  test "airports are suggested in Thai and English" do
    get airports_path(q: "กรุงเทพ")
    assert_equal [ { "text" => "สุวรรณภูมิ (BKK)", "detail" => "Bangkok, TH" }, { "text" => "ดอนเมือง (DMK)", "detail" => "Bangkok, TH" } ],
                 response.parsed_body
    get airports_path(q: " ")
    assert_empty response.parsed_body
  end

  test "every page asks for the password" do
    login = ->(password) { { "Authorization" => ActionController::HttpAuthentication::Basic.encode_credentials("anyone", password) } }
    with_config(password: "ความลับ-1") do
      [ root_path, flights_path(search), hotels_path, airports_path(q: "bkk") ].each do |path|
        get path
        assert_response :unauthorized
        get path, headers: login.call("wrong")
        assert_response :unauthorized
        get path, headers: login.call("ความลับ-1")
        assert_response :success
      end
      get flights_results_path(search), headers: FRAME
      assert_response :unauthorized
      get rails_health_check_path
      assert_response :success
    end
    assert_empty FakePlatform.queries
  end

  test "production without a password lets nobody in" do
    old = Rails.env
    Rails.env = "production"
    get root_path
    assert_response :service_unavailable
  ensure
    Rails.env = old
  end

  test "the security policy allows our own scripts only" do
    get root_path
    policy = response.headers["Content-Security-Policy"]
    assert_match(/script-src 'self' 'nonce-/, policy)
    assert_match(/default-src 'self'/, policy)
  end
end
