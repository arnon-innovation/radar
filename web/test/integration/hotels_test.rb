require "test_helper"

class HotelsTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2027, 1, 5, 12)
    FakePlatform.answer = ->(_query) { [ room ] }
  end

  def search(**changes) = { place: "ภูเก็ต", check_in: "2027-02-10", check_out: "2027-02-12", adults: 2, **changes }

  def results(**changes)
    get hotels_results_path(search(**changes)), headers: { "Turbo-Frame" => "results" }
    assert_response :success
  end

  test "the empty form searches nothing" do
    get hotels_path

    assert_select "nav a[aria-current=page]", text: "โรงแรม"
    assert_select "form.search[action='/hotels']"
    assert_select "turbo-frame", 0
    assert_select ".error", text: /./, count: 0
  end

  test "a search is handed to the results frame, without searching yet" do
    get hotels_path(search(place: "  ภูเก็ต  "))

    assert_select "title", "ที่พักใน ภูเก็ต | Radar"
    frame = URI(css_select("turbo-frame#results").first["src"])
    assert_equal "/hotels/results", frame.path
    assert_equal({ "place" => "ภูเก็ต", "check_in" => "2027-02-10", "check_out" => "2027-02-12", "adults" => "2" },
                 Rack::Utils.parse_query(frame.query))
    assert_empty FakePlatform.queries
  end

  test "impossible searches are explained and never sent" do
    { { place: " " } => "ใส่เมืองหรือย่าน", { place: "ก" * 81 } => "ชื่อยาวเกินไป", { check_in: "" } => "ใส่วันเช็กอิน",
      { check_out: "x" } => "ใส่วันเช็กเอาต์", { check_in: "2027-01-04" } => "วันเช็กอินผ่านมาแล้ว",
      { check_out: "2027-02-10" } => "วันเช็กเอาต์ต้องหลังวันเช็กอิน", { check_out: "2027-03-13" } => "พักได้ไม่เกิน 30 คืน",
      { check_in: "2028-01-01", check_out: "2028-01-02" } => "ค้นล่วงหน้าได้ไม่เกิน 11 เดือน",
      { adults: 7 } => "ผู้เข้าพักต้องเป็น 1 ถึง 6 คน" }.each do |change, message|
      get hotels_path(search(**change))
      assert_select ".error", text: message
      assert_select "turbo-frame", 0
      results(**change)
      assert_select ".notice", text: /ไม่ถูกต้อง/
    end
    assert_empty FakePlatform.queries
    assert_equal 0, LiveSearch.count
  end

  test "places to stay are listed cheapest first with their details" do
    FakePlatform.answer = lambda do |_|
      [ room(price: 31_651, name: "St. Regis", stars: 5, rating: 4.63, rating_scale: 5, review_count: 3822,
             website: "http://regis.example", image_url: "https://img.example/a.jpg"),
        room(price: 2473, name: "Siam Suite", property_type: "vacation rental", seller: "Airbnb", booking_url: "https://airbnb.example/1") ]
    end
    results

    assert_equal [ "Siam Suite", "St. Regis" ], css_select(".stay h3").map(&:text)
    assert_equal [ "฿2,473", "฿31,651" ], css_select(".price > strong").map(&:text)
    assert_equal [ nil, "hotel" ], css_select(".offer").map { |item| item["data-tags"] }
    assert_select ".offer:first-child .stay p", text: "บ้านเช่า"
    assert_select ".offer:first-child a[href='https://airbnb.example/1']", text: "ดูที่ Airbnb"
    assert_select ".offer:last-child" do
      assert_select "p", text: "โรงแรม · 5 ดาว"
      assert_select "p", text: "คะแนน 4.6/5 (3,822 รีวิว)"
      assert_select ".price span", text: "คืนละ ฿15,826"
      assert_select "a[href='http://regis.example'][rel~=noopener]", text: "เว็บไซต์ที่พัก"
      assert_select "img[src='https://img.example/a.jpg'][referrerpolicy=no-referrer]"
    end
    assert_select ".hint", text: /รวม 2 คืน สำหรับ 1 ห้อง/
    query = FakePlatform.queries.first
    assert_equal [ "ภูเก็ต", Date.new(2027, 2, 10), Date.new(2027, 2, 12), "THB" ], [ query.city, query.check_in, query.check_out, query.currency ]
    assert_equal [ { adults: 2, children_ages: [] } ], query.rooms
  end

  test "children are sent by age, also when booking sites are compared" do
    FakePlatform.answer = ->(_) { [ room(hotel_id: "Chg_a-1") ] }
    results(children: "0, 7")
    assert_equal "0, 7", Rack::Utils.parse_query(URI(css_select("a.compare").first["href"]).query)["children"]
    prices(children: "0, 7")
    assert_equal [ [ { adults: 2, children_ages: [ 0, 7 ] } ] ] * 2, FakePlatform.queries.map(&:rooms)

    { "x" => /ใส่อายุ/, "1,2,3,4,5,6,7" => /ไม่เกิน 6 คน/ }.each do |children, message|
      get hotels_path(search(children: children))
      assert_select "#children_error", text: message
    end
  end

  # Stands in for the connection of the real LiteAPI provider.
  class FakeLiteAPI
    attr_reader :bodies

    def initialize = @bodies = []

    def post(_url, body:, **)
      @bodies << body
      { "data" => [ { "hotelId" => "lp1", "roomTypes" => [ { "offerId" => "o", "offerRetailRate" => { "amount" => 8000, "currency" => "THB" }, "rates" => [ { "name" => "Deluxe" } ] } ] } ],
        "hotels" => [ { "id" => "lp1", "name" => "Thee Bangkok", "rating" => 8.6 } ] }
    end
  end

  def with_liteapi
    fake = FakeLiteAPI.new
    TravelRadar.configure { |config| config.provider :liteapi, api_key: "lite", http: fake, enabled: true }
    yield fake
  ensure
    TravelRadar.configure { |config| config.provider :liteapi, enabled: false }
  end

  test "LiteAPI is asked around the place, and shares an offer with the same hotel elsewhere" do
    FakePlatform.answer = ->(_) { [ room(hotel_id: "Chg_a-1", website: "https://thee.example") ] }
    with_liteapi do |fake|
      results(children: "7")

      assert_equal [ 7.9, 98.3, 20_000, "TH", [ { adults: 2, children: [ 7 ] } ] ],
                   fake.bodies.first.values_at(:latitude, :longitude, :radius, :guestNationality, :occupancies)
      assert_equal "ภูเก็ต", FakePlatform.queries.first.city
      assert_select ".offer", 1
      assert_select ".offer[data-rating='0.86'] .price > strong", text: "฿8,000"
      assert_select ".price span", text: "ราคาจาก LiteAPI จองผ่านหน้านี้ไม่ได้"
      assert_select ".price span", text: "Google Hotels ฿9,000"
      assert_select ".offer a[href='https://thee.example']"
      assert_select "turbo-frame#prices_Chg_a-1 a.compare", 1
      assert_select ".hint a", text: "© OpenStreetMap contributors"

      prices
      assert_equal 1, fake.bodies.size, "it cannot be asked about one hotel"
    end
  end

  test "a hotel of LiteAPI alone has no button that would waste a search" do
    FakePlatform.answer = ->(_) { [] }
    with_liteapi { results }

    assert_select ".offer", 1
    assert_select ".offer turbo-frame, .offer a", 0
  end

  test "without the coordinates of the place the others still answer" do
    with_liteapi do |fake|
      results(place: "Atlantis")
      assert_select ".hint", text: /ไม่ได้ค้น LiteAPI/
      TravelRadar.directory.down = true
      results
      assert_select ".hint", text: /ไม่ได้ค้น LiteAPI/
      assert_select ".offer", 1
      assert_empty fake.bodies
    end
  end

  test "an offer with hardly any details, bad links and markup in its name is shown safely" do
    FakePlatform.answer = lambda do |_|
      [ room(name: "<script>alert(1)</script>", property_type: nil, nights: 1, website: "javascript:alert(1)", image_url: "http://img.example/a.jpg") ]
    end
    results(check_out: "2027-02-11")

    assert_select ".offer script, .offer a, .offer img", 0
    assert_select ".stay h3", text: "<script>alert(1)</script>"
    assert_select ".offer[data-tags=hotel]", 1
    assert_select ".price span", 0
  end

  test "fees paid at the hotel are listed, in the currency they are asked in" do
    fees = [ TravelRadar::Money.of(300, "THB"), TravelRadar::Money.of("12.5", "USD"), TravelRadar::Money.of(0, "THB") ]
    FakePlatform.answer = ->(_) { [ room(nights: 1, pay_at_property: fees) ] }
    results(check_out: "2027-02-11")

    assert_select ".price span", text: "จ่ายเพิ่มที่พัก ฿300 + 12.50 USD"
  end

  test "a rental without a booking link names the site that lets it" do
    FakePlatform.answer = ->(_) { [ room(property_type: "vacation rental", website: "https://www.agoda.com/x?y=1") ] }
    results

    assert_select ".offer a[href='https://www.agoda.com/x?y=1']", text: "ดูที่ agoda.com"
  end

  test "the same hotel from two sellers is one offer with both prices" do
    FakePlatform.answer = ->(_) { [ room(seller: "Agoda"), room(price: 9500, seller: "Booking.com") ] }
    results

    assert_select ".offer", 1
    assert_select ".price span", text: "Booking.com ฿9,500"
  end

  test "the same search is answered from the cache, and flights share the quota" do
    results
    results(place: " ภูเก็ต ")
    assert_equal 1, FakePlatform.queries.size

    with_config(monthly_searches: 1) do
      get flights_results_path(from: "BKK", to: "NRT", depart_on: "2027-02-10"), headers: { "Turbo-Frame" => "results" }
      assert_select ".notice", text: /โควตาค้นหาของเดือนนี้ครบแล้ว/
    end
    assert_equal 1, FakePlatform.queries.size
  end

  test "nothing found and a failure are told apart" do
    FakePlatform.answer = ->(_) { [] }
    results
    assert_select ".notice", text: /ไม่พบที่พัก/
    FakePlatform.answer = ->(_) { raise TravelRadar::RateLimitError, "test-key" }
    results(adults: 1)
    assert_select ".notice", text: /โควตาหมด/
    assert_no_match "test-key", response.body
  end

  def prices(**changes)
    get hotels_prices_path(search(provider: "fake", hotel: "Chg_a-1", **changes)), headers: { "Turbo-Frame" => "prices_Chg_a-1" }
    assert_response :success
  end

  test "a hotel without a booking site offers to compare prices, in a frame of its own, without searching yet" do
    FakePlatform.answer = lambda do |_|
      [ room(name: "A", hotel_id: "Chg_a-1"), room(name: "B", hotel_id: "Chg_b", booking_url: "https://airbnb.example/1"),
        room(name: "C"), room(name: "D", hotel_id: "bad id\"") ]
    end
    results

    assert_select ".offer turbo-frame", 1
    link = URI(css_select("turbo-frame#prices_Chg_a-1:not([target]) a.compare").first["href"])
    assert_equal "/hotels/prices", link.path
    assert_equal({ "place" => "ภูเก็ต", "check_in" => "2027-02-10", "check_out" => "2027-02-12", "adults" => "2",
                   "provider" => "fake", "hotel" => "Chg_a-1" }, Rack::Utils.parse_query(link.query))
    assert_equal 1, FakePlatform.queries.size
  end

  test "the booking sites of one hotel are listed cheapest first, and asked for once" do
    FakePlatform.answer = lambda do |_|
      [ room(price: 9500, seller: "Agoda", booking_url: "https://agoda.example/1"),
        room(price: 9000, seller: "<b>Trip</b>", booking_url: "https://trip.example/1", sponsored: true), room(price: 1, seller: "Google Hotels") ]
    end
    2.times { prices }

    assert_select "turbo-frame#prices_Chg_a-1 .sites li", 2
    assert_equal [ "<b>Trip</b>", "Agoda" ], css_select(".sites li > span:first-child").map(&:text)
    assert_equal [ "฿9,000", "฿9,500" ], css_select(".sites strong").map(&:text)
    assert_select ".sites a[href='https://trip.example/1'][target=_blank][rel~=noopener]"
    assert_select ".sites li:first-child .tag", text: "โฆษณา"
    assert_select ".sites .tag", 1
    assert_equal [ { fake: "Chg_a-1" } ], FakePlatform.queries.map(&:hotel_ids)
    assert_equal 1, LiveSearch.count
  end

  test "no booking site, a failure and a spent quota are explained in the frame that asked" do
    prices
    assert_select "turbo-frame#prices_Chg_a-1 .hint", text: /ไม่พบเว็บจอง/
    FakePlatform.answer = ->(_) { raise TravelRadar::RateLimitError, "test-key" }
    prices(adults: 1)
    assert_select "turbo-frame#prices_Chg_a-1 .hint", text: /โควตาหมด/
    with_config(monthly_searches: 2) do
      prices(adults: 3)
      assert_select "turbo-frame#prices_Chg_a-1 .notice", text: /โควตาค้นหาของเดือนนี้ครบแล้ว/
    end
  end

  test "prices are not asked for with a bad hotel or from a plain link" do
    [ { hotel: "a b" }, { hotel: "" }, { hotel: "a" * 201 }, { provider: "nobody" }, { adults: 7 } ].each do |change|
      prices(**change)
      assert_select ".notice", text: /ไม่ถูกต้อง/
    end
    get hotels_prices_path(search(provider: "fake", hotel: "Chg_a-1"))
    assert_redirected_to hotels_path(search)
    assert_empty FakePlatform.queries
    assert_equal 0, LiveSearch.count
  end

  test "a plain link to the results spends nothing" do
    get hotels_results_path(search)
    assert_redirected_to hotels_path(search)
    assert_empty FakePlatform.queries
  end
end
