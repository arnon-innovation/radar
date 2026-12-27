# frozen_string_literal: true

require "test_helper"

class DirectoryTest < RadarTest
  AIRPORTS = <<~CSV
    "id","type","name","latitude_deg","longitude_deg","iso_country","municipality","scheduled_service","icao_code","iata_code","keywords"
    1,"medium_airport","Narita International Airport",35.76,140.38,"JP","Narita","yes","RJAA","NRT","TYO, Tokyo, 成田空港"
    2,"large_airport","Suvarnabhumi Airport",13.68,100.74,"TH","Bangkok","yes","VTBS","BKK",
    3,"large_airport","Don Mueang International Airport",13.91,100.60,"TH","Bangkok","yes","VTBD","DMK","Old ""Bangkok"" Airport"
    4,"small_airport","Quiet Field",15.0,100.0,"TH","Bangkok Noi","no",,"QQQ",
    5,"heliport","No code",1.0,1.0,"TH","Bangkok","no",,,
    6,"closed","Gone",1.0,1.0,"TH","Bangkok","no",,"ZZZ",
  CSV

  def setup = @dir = Dir.mktmpdir
  def teardown = super.then { FileUtils.remove_entry(@dir) }

  def directory(options = {}, **fakes)
    TravelRadar::Directory.new(cache_dir: @dir, timeout: 2, urls: fakes.transform_values(&:url), **options)
  end

  def airline(id, iata, name, links, **more)
    { airline: id, iata: iata, name: name, links: links.to_s, **more }.transform_values { |value| { value: value } }
  end

  def osm(*elements, **more) = { elements: elements, **more }

  def hotel(id, lat, **tags)
    { type: "node", id: id, lat: lat, lon: 100.5, tags: { name: "Hotel #{id}", tourism: "hotel", **tags } }
  end

  def test_airports
    fake = platform(body: AIRPORTS)
    directory = directory(airports: fake)

    assert_equal %w[BKK DMK NRT], directory.airports.map(&:iata_code)
    assert_equal %w[BKK DMK], directory.airports(" bangkok ").map(&:iata_code)
    assert_equal %w[BKK DMK QQQ], directory.airports("Bangkok", scheduled_only: false).map(&:iata_code)
    assert_equal [%w[NRT]] * 4, (%w[TYO nrt rjaa 成田空港].map { |text| directory.airports(text).map(&:iata_code) })
    assert_equal [%w[NRT], []], [directory.airports(country: "jp"), directory.airports("nowhere")].map { |l| l.map(&:iata_code) }
    airport = directory.airport("bkk")
    assert_equal ["Suvarnabhumi Airport", "TH", 13.68, true], [airport.name, airport.country, airport.latitude, airport.scheduled_service]
    assert_nil directory.airport("ZZZ")
    assert_equal 1, fake.requests.size
    assert_equal "Bangkok", JSON.parse(airport.to_json)["city"]
  end

  def label(iata, text, **own) = { iata: iata, name: text, **own }.transform_values { |value| { value: value } }

  def test_airports_are_also_found_by_their_names_in_another_language
    rows = [label("BKK", "ท่าอากาศยานสุวรรณภูมิ", own: "true"), label("BKK", "กรุงเทพมหานคร"), label("BKK", "กรุงเทพฯ"),
            label("DMK", "กรุงเทพมหานคร"), label("NRT", "โตเกียว")]
    names = platform(body: { results: { bindings: rows } })
    directory = directory({ language: "th" }, airports: platform(body: AIRPORTS), wikidata: names)

    assert_equal %w[BKK DMK], directory.airports("กรุงเทพ").map(&:iata_code)
    assert_equal [%w[BKK], %w[NRT], %w[BKK DMK]],
                 (%w[สุวรรณภูมิ โตเกียว bangkok].map { |text| directory.airports(text).map(&:iata_code) })
    assert_equal "ท่าอากาศยานสุวรรณภูมิ", directory.airport("BKK").local_name
    assert_nil directory.airport("DMK").local_name
    assert_equal 1, names.requests.size
    query = names.requests.first.params["query"]
    assert_includes query, 'LANG(?name) = "th"'
    assert_includes query, 'VALUES ?iata { "BKK" "DMK" "NRT" }'
  end

  def test_airports_do_without_local_names_when_these_cannot_be_had
    down = platform(status: 503)
    [down, platform(body: { nope: 1 })].each do |names|
      directory = directory({ language: "th" }, airports: platform(body: AIRPORTS), wikidata: names)
      assert_equal %w[BKK DMK], directory.airports("bangkok").map(&:iata_code)
      assert_kind_of TravelRadar::ProviderError, directory.names_error
    end
    assert_equal 2, down.requests.size, "tried twice"
    assert_equal 1, Dir["#{@dir}/*"].size, "a failure is not kept"
    assert_raises(TravelRadar::InvalidQuery) { directory({ language: 'th") }' }) }
  end

  def test_local_names_of_one_batch_survive_the_failure_of_another
    codes = ("AAA".."AZZ").to_a.first(600)
    list = AIRPORTS.lines.first + codes.map { |c| %(1,"large_airport","#{c}",1.0,1.0,"TH","X","yes",,"#{c}",\n) }.join
    failing = true
    names = platform(body: lambda { |request|
      next "<html>" if failing && request.params["query"].include?('"AAA"')

      code = request.params["query"].include?('"AAA"') ? "AAA" : "AXB"
      { results: { bindings: [label(code, "ชื่อ", own: "true")] } }
    })
    named = -> { directory({ language: "th" }, airports: platform(body: list), wikidata: names).then { |d| [d.airports("ชื่อ").size, d.names_error.nil?] } }

    assert_equal [1, false], named.call
    failing = false
    names.requests.clear
    assert_equal [2, true], named.call
    assert_equal 1, names.requests.size, "only the missing batch is asked again"
  end

  def test_airlines_sharing_a_code_are_ranked_by_how_well_known_they_are
    rows = [airline("q1", "SL", "Southeast Airlines", 2, country: "US"), airline("q2", "SL", "Thai Lion Air", 18, country: "TH"),
            airline("q2", "SL", "Thai Lion Air", 18, country: "CN"), airline("q3", "TG", "Thai Airways", 63, icao: "THA", country: "TH"),
            airline("q4", "ABC", "Bad code", 99)]
    directory = directory(wikidata: platform(body: { results: { bindings: rows } }))

    assert_equal ["Thai Airways", "Thai Lion Air", "Southeast Airlines"], directory.airlines.map(&:name)
    assert_equal "Thai Lion Air", directory.airline("sl").name
    assert_equal ["Thai Airways", "Thai Lion Air"], directory.airlines("thai", country: "TH").map(&:name)
    assert_equal ["Thai Airways"], directory.airlines("THA").first(1).map(&:name)
  end

  def test_hotels_around_the_largest_city_of_that_name
    towns = [{ type: "node", id: 1, lat: 1.0, lon: 1.0, tags: { place: "city", population: "10" } },
             { type: "relation", id: 2, center: { lat: 13.75, lon: 100.5 }, tags: { place: "town", population: "9000" } }]
    fake = platform(body: lambda { |request|
      next osm(*towns) if request.params["data"].include?("place")

      osm(hotel(7, 13.77, website: "javascript:alert(1)", stars: "4S", "contact:phone": "+66 2", "addr:housenumber": "1",
                          "addr:street": "Rama I", "addr:postcode": "10330"),
          hotel(8, 13.76, tourism: "hostel", website: "https://h.example", "name:en": "Eight"))
    })
    hotels = directory(hotels: fake).hotels(city: "Bangkok", country: "th", radius: 3000)

    assert_includes fake.requests.last.params["data"], "(around:3000,13.75,100.5)"
    assert_equal [["node/8", 1112, "hostel", "https://h.example", "Eight"], ["node/7", 2224, "hotel", nil, nil]],
                 (hotels.map { |h| [h.id, h.distance, h.kind, h.website, h.name_en] })
    assert_equal ["1 Rama I, 10330", 4, "+66 2"], [hotels.last.address, hotels.last.stars, hotels.last.phone]
    assert_equal ["Hotel 7"], directory(hotels: fake).hotels(city: "Bangkok", country: "TH", radius: 3000, kinds: :hotel).map(&:name)
    assert_equal 2, fake.requests.size, "the second search comes from the disk"
  end

  def test_hotels_by_point_and_none_found
    fake = platform(body: osm)
    assert_empty directory(hotels: fake).hotels(latitude: 13.7, longitude: 100)
    assert_includes fake.requests.first.params["data"], "(around:5000,13.7,100.0)"
    assert_raises(TravelRadar::InvalidQuery) { directory(hotels: fake).hotels(city: "Atlantis", country: "TH") }
  end

  def phuket(**changes)
    { name: "ภูเก็ต", addresstype: "province", lat: "7.93", lon: "98.35", boundingbox: %w[7.75 8.20 98.25 98.48],
      address: { country_code: "th" } }.merge(changes)
  end

  def test_a_place_by_its_name
    fake = platform(body: [phuket])
    place = directory({ language: "th" }, places: fake).place("  ภูเก็ต ")

    assert_equal ["ภูเก็ต", "province", "TH", 7.93, 98.35], [place.name, place.kind, place.country, place.latitude, place.longitude]
    assert_in_delta 28_000, place.radius, 500
    assert_equal ["ภูเก็ต", "settlement", "th", "1"], fake.requests.first.params.values_at("q", "featureType", "accept-language", "limit")
    assert_match(%r{\Atravel_radar/}, fake.requests.first.headers["user-agent"])
    directory({ language: "th" }, places: fake).place("ภูเก็ต")
    assert_equal 1, fake.requests.size, "the second search comes from the disk"
  end

  def test_an_unknown_place_is_nil_and_asked_for_once
    fake = platform(body: [])
    2.times { assert_nil directory(places: fake).place("Atlantis") }
    assert_equal 1, fake.requests.size
    assert_raises(TravelRadar::InvalidQuery) { directory(places: fake).place(" ") }
  end

  def test_a_place_that_cannot_be_looked_up_is_a_failure
    [{ status: 429 }, { body: { error: "x" } }, { body: [phuket(lat: "x")] }, { body: [phuket(boundingbox: nil)] }].each do |answer|
      assert_raises(TravelRadar::ProviderError, answer.inspect) { directory(places: platform(**answer)).place("ภูเก็ต") }
    end
    assert_empty Dir["#{@dir}/*"]
  end

  def test_a_city_name_cannot_change_the_query
    fake = platform(body: osm)
    assert_raises(TravelRadar::InvalidQuery) { directory(hotels: fake).hotels(city: "a\"];out;\n.*\\", country: "TH") }

    assert_includes fake.requests.first.params["data"], %q(~"^a\"\\\\];out; \\\\.\\\\*\\\\\\\\$",i])
  end

  def test_bad_hotel_searches_ask_nothing
    fake = platform
    [{ city: "Bangkok" }, { country: "TH" }, { city: "Bangkok", country: "Thailand" }, { latitude: 91, longitude: 0 },
     { latitude: "13);out;", longitude: 100 }, { latitude: 1, longitude: 1, radius: 90_000 },
     { latitude: 1, longitude: 1, kinds: ["museum"] }].each do |query|
      assert_raises(TravelRadar::InvalidQuery, query.inspect) { directory(hotels: fake).hotels(**query) }
    end
    assert_empty fake.requests
  end

  def test_an_old_copy_is_used_when_the_source_is_down
    directory(airports: platform(body: AIRPORTS)).airports
    File.utime(Time.now, Time.now - (40 * 86_400), *Dir["#{@dir}/*.json"])

    assert_equal "BKK", directory(airports: platform(status: 503)).airport("BKK").iata_code
    fresh = platform(body: AIRPORTS.sub("Suvarnabhumi", "Renamed"))
    assert_equal "Renamed Airport", directory(airports: fresh).airport("BKK").name
  end

  def test_failures_are_raised_and_not_kept
    { airports: [:airports, "<html>"], wikidata: [:airlines, { nope: 1 }] }.each do |source, (list, body)|
      assert_raises(TravelRadar::ProviderError) { directory(source => platform(body: body)).public_send(list) }
    end
    gave_up = platform(body: osm(remark: "runtime error: Query timed out"))
    error = assert_raises(TravelRadar::ProviderError) { directory(hotels: gave_up).hotels(latitude: 1, longitude: 1) }
    assert_match(/timed out/, error.message)
    assert_raises(TravelRadar::RateLimitError) { directory(hotels: platform(status: 429)).hotels(latitude: 1, longitude: 1) }
    assert_empty Dir["#{@dir}/*"]
  end

  def test_a_cache_that_cannot_be_written_is_no_problem
    file = File.join(@dir, "file").tap { |path| File.write(path, "") }
    directory = TravelRadar::Directory.new(cache_dir: file, urls: { airports: platform(body: AIRPORTS).url })

    assert_equal 3, directory.airports.size
  end

  def test_cache_dir
    assert_equal ["/x/travel_radar", "/h/.cache/travel_radar", "#{Dir.tmpdir}/travel_radar"],
                 ([{ "XDG_CACHE_HOME" => "/x" }, { "HOME" => "/h" }, {}].map { |env| TravelRadar::FileCache.default_dir(env) })
  end
end
