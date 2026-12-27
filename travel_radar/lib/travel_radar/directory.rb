# frozen_string_literal: true

require "csv"

module TravelRadar
  # local_name and local_keywords (other names, and those of the city) are in the language of the directory, if any.
  Airport = Data.define(:iata_code, :icao_code, :name, :city, :country, :latitude, :longitude, :size,
                        :scheduled_service, :keywords, :local_name, :local_keywords) do
    include Serializable

    def initialize(local_name: nil, local_keywords: [], **rest) = super
  end

  Airline = Data.define(:iata_code, :icao_code, :name, :country, :links) { include Serializable }

  # A place to stay, without prices. distance is in meters from the center of the search.
  Lodging = Data.define(:id, :name, :name_en, :kind, :latitude, :longitude, :distance, :address, :stars, :rooms,
                        :phone, :email, :website) { include Serializable }

  # A city, district or the like. radius is about how far it reaches from its center, in meters.
  Place = Data.define(:name, :kind, :country, :latitude, :longitude, :radius) { include Serializable }

  # Lists of airports, airlines and hotels from open data. No key and no quota, but no prices or availability.
  # Failures are raised as ProviderError.
  class Directory
    include QueryChecks

    ATTRIBUTION = {
      airports: "OurAirports (public domain)",
      airlines: "Wikidata (CC0)",
      airport_names: "Wikidata (CC0)",
      hotels: "© OpenStreetMap contributors (ODbL), https://www.openstreetmap.org/copyright",
      places: "© OpenStreetMap contributors (ODbL), https://www.openstreetmap.org/copyright"
    }.freeze

    URLS = {
      airports: "https://davidmegginson.github.io/ourairports-data/airports.csv",
      wikidata: "https://query.wikidata.org/sparql",
      hotels: "https://overpass-api.de/api/interpreter",
      places: "https://nominatim.openstreetmap.org/search"
    }.freeze

    DAY = 86_400
    PLACE_TIMEOUT = 5 # someone is waiting for this one
    SIZES = %w[large_airport medium_airport small_airport].freeze
    PLACES = %w[city town island municipality village].freeze
    KINDS = %w[hotel hostel guest_house motel apartment].freeze

    # Airlines with an IATA code in use. links counts the Wikipedia articles, to tell apart those sharing a code.
    AIRLINES_QUERY = <<~SPARQL
      SELECT ?airline ?iata ?icao ?name ?country ?links WHERE {
        ?airline p:P229 ?code ; wdt:P31/wdt:P279* wd:Q46970 ; wikibase:sitelinks ?links ; rdfs:label ?name .
        ?code ps:P229 ?iata .
        FILTER(LANG(?name) = "en")
        FILTER NOT EXISTS { ?code pq:P582 ?codeEnd }
        FILTER NOT EXISTS { ?airline wdt:P576 ?end }
        OPTIONAL { ?airline wdt:P230 ?icao } OPTIONAL { ?airline wdt:P17/wdt:P297 ?country }
      }
    SPARQL

    # Set when some names in the language could not be had. The next Directory tries those again.
    attr_reader :names_error

    # With a language such as "th", airports can also be found by their names in that language.
    def initialize(cache_dir: FileCache.default_dir, timeout: 60, urls: {}, language: nil)
      @language = language&.to_s
      invalid!("language must be a code such as \"th\"") unless @language.nil? || @language.match?(/\A[a-z]{2,3}\z/)
      @cache = FileCache.new(cache_dir)
      @http = HTTP.new(timeout: timeout)
      @place_http = HTTP.new(timeout: [timeout, PLACE_TIMEOUT].min)
      @urls = URLS.merge(urls)
    end

    # Airports with an IATA code, best match first. Finds codes, city codes (TYO), names and cities.
    def airports(text = nil, country: nil, scheduled_only: true)
      list = in_country(all_airports, country)
      list = list.select(&:scheduled_service) if scheduled_only
      search(list, text) do |a|
        [[a.iata_code, a.icao_code, *a.keywords], [a.city, a.name, a.local_name, *a.local_keywords]]
      end
    end

    def airport(code) = all_airports.find { |airport| airport.iata_code == code.to_s.strip.upcase }

    # Best match first, then the best known.
    def airlines(text = nil, country: nil)
      search(in_country(all_airlines, country), text) { |a| [[a.iata_code, a.icao_code], [a.name]] }
    end

    # The best known airline using this code: small or former airlines can share it.
    def airline(code) = all_airlines.find { |airline| airline.iata_code == code.to_s.strip.upcase }

    # The best known city, district or the like of that name in any language, or nil. Gives the coordinates for a search
    # of hotels. The public server is not for suggestions while typing: ask it once, for what was typed in the end.
    def place(text)
      text = text.to_s.strip.squeeze(" ")
      invalid!("give the name of a place") if text.empty?
      found = @cache.fetch("place-by-name/1/#{@language}/#{text.downcase}", max_age: 30 * DAY) { download_places(text) }
      found.first&.then { |place| Place.new(**place) }
    end

    # Places to stay within radius meters of the city center, or of a point. Nearest first.
    def hotels(city: nil, country: nil, latitude: nil, longitude: nil, radius: 5000, kinds: KINDS)
      radius = count(radius, 1..25_000, "radius (meters)")
      kinds = Array(kinds).map(&:to_s)
      invalid!("kinds must be some of #{KINDS.join(", ")}") if kinds.empty? || (kinds - KINDS).any?
      point = latitude && longitude ? [coordinate(latitude, 90), coordinate(longitude, 180)] : center(city, country)
      found = @cache.fetch("hotels/#{point.join(",")}/#{radius}", max_age: 7 * DAY) { download_hotels(point, radius) }
      found.map { |hotel| Lodging.new(**hotel) }.select { |hotel| kinds.include?(hotel.kind) }
    end

    private

    def all_airports
      @all_airports ||= begin
        airports = @cache.fetch("airports/1", max_age: 30 * DAY) { download_airports }
        names = @language ? local_names(airports) : {}
        airports.map { |airport| Airport.new(**airport, **names.fetch(airport[:iata_code].to_sym, {})) }
      end
    end

    # { BKK: { local_name: "...", local_keywords: [...] } }. Wikidata gives up after a minute, so it is asked for some
    # airports at a time, and what it did answer is kept. The airports are still useful when some of this fails.
    def local_names(airports)
      codes = airports.select { |airport| airport[:scheduled_service] }.map { |airport| airport[:iata_code] }
      rows = codes.each_slice(500).each_slice(3).flat_map do |batches|
        batches.map { |batch| Thread.new { names_of(batch) } }.flat_map(&:value)
      end
      rows.group_by { |row| row[:iata].to_sym }.transform_values do |names|
        own, others = names.partition { |row| row[:own] }.map { |list| list.map { |row| row[:name] }.uniq }
        { local_name: own.first, local_keywords: own.drop(1) + others }
      end
    end

    def names_of(codes)
      attempts = 0
      @cache.fetch("airport-names/1/#{@language}/#{codes.join}", max_age: 30 * DAY) do
        wikidata(names_query(codes)).map { |row| row.transform_keys(&:to_sym) }
      rescue ProviderError
        (attempts += 1) < 2 ? retry : raise
      end
    rescue ProviderError => e
      @names_error = e
      []
    end

    def all_airlines
      @all_airlines ||= @cache.fetch("airlines/1", max_age: 30 * DAY) { download_airlines }
                              .map { |airline| Airline.new(**airline) }
    end

    def in_country(list, country)
      return list if country.nil?

      country = code(country, /\A[A-Z]{2}\z/, "country (2 letters)")
      list.select { |item| item.country == country }
    end

    # The block gives the codes and the names of an item. The order of the list decides between equal matches.
    def search(list, text)
      text = text.to_s.strip.downcase
      return list if text.empty?

      ranked = list.each_with_index.filter_map do |item, index|
        codes, names = yield(item).map { |values| values.compact.map(&:downcase) }
        rank = if codes.first == text then 0
               elsif codes.include?(text) || names.include?(text) then 1
               elsif names.any? { |name| name.start_with?(text) } then 2
               elsif text.size > 2 && (names + codes).any? { |value| value.include?(text) } then 3
               end
        rank && [rank, index, item]
      end
      ranked.sort_by { |rank, index, _| [rank, index] }.map(&:last)
    end

    def download_airports
      rows = CSV.parse(@http.get_text(@urls[:airports]), headers: true)
      airports = rows.filter_map do |row|
        next if row["iata_code"].to_s.empty? || row["type"] == "closed"

        { iata_code: row["iata_code"], icao_code: presence(row["icao_code"]), name: row["name"],
          city: presence(row["municipality"]), country: row["iso_country"], latitude: Float(row["latitude_deg"]),
          longitude: Float(row["longitude_deg"]), size: row["type"], scheduled_service: row["scheduled_service"] == "yes",
          keywords: row["keywords"].to_s.split(",").map(&:strip).reject(&:empty?) }
      end
      raise ProviderError, "the airport list is empty" if airports.empty?

      airports.sort_by { |a| [SIZES.index(a[:size]) || SIZES.size, a[:iata_code]] }
    rescue CSV::MalformedCSVError, ArgumentError, TypeError => e
      raise ProviderError, "airport list not understood (#{e.class})"
    end

    def names_query(codes)
      <<~SPARQL
        SELECT DISTINCT ?iata ?own ?name WHERE {
          VALUES ?iata { #{codes.grep(/\A[A-Z0-9]{3}\z/).map { |code| "\"#{code}\"" }.join(" ")} }
          ?airport wdt:P238 ?iata .
          { ?airport rdfs:label ?name . BIND(true AS ?own) }
          UNION { ?airport wdt:P931 ?place . ?place wdt:P1082 ?people ; rdfs:label|skos:altLabel ?name . }
          FILTER(LANG(?name) = "#{@language}")
        }
      SPARQL
    end

    def wikidata(query)
      answer = @http.get(@urls[:wikidata], params: { query: query, format: "json" })
      answer.fetch("results").fetch("bindings").map { |row| row.transform_values { |cell| cell["value"] } }
    rescue KeyError, NoMethodError => e
      raise ProviderError, "Wikidata answer not understood (#{e.class})"
    end

    def download_airlines
      rows = wikidata(AIRLINES_QUERY)
      raise ProviderError, "the airline list is empty" if rows.empty?

      rows.uniq { |row| row.values_at("airline", "iata") }.select { |row| row["iata"].match?(/\A[A-Z0-9]{2}\z/) }
          .map do |row|
            { iata_code: row["iata"], icao_code: row["icao"], name: row["name"], country: row["country"],
              links: row["links"].to_i }
          end.sort_by { |airline| [-airline[:links], airline[:name]] }
    end

    # Several places can have the name: the one with the most people wins.
    def center(city, country)
      city = city.to_s.strip
      invalid!("give a city and its country, or latitude and longitude") if city.empty? || country.nil?
      country = code(country, /\A[A-Z]{2}\z/, "country (2 letters)")
      places = @cache.fetch("place/#{country}/#{city.downcase}", max_age: 30 * DAY) do
        overpass(<<~QL).map { |place| { tags: place["tags"], point: point(place) } }
          area["ISO3166-1"="#{country}"]->.country;
          nwr(area.country)["place"~"^(#{PLACES.join("|")})$"][~"^name(:[a-z]+)?$"~"^#{pattern(city)}$",i];
          out tags center;
        QL
      end
      best = places.min_by { |p| [-p[:tags][:population].to_i, PLACES.index(p[:tags][:place])] } if places.any?
      best ? best[:point] : invalid!("OpenStreetMap has no city #{city.inspect} in #{country}")
    end

    def download_hotels(center, radius)
      overpass(<<~QL).map { |place| lodging(place, center) }.sort_by { |hotel| hotel[:distance] }
        nwr["tourism"~"^(#{KINDS.join("|")})$"]["name"](around:#{radius},#{center.join(",")});
        out tags center;
      QL
    end

    def download_places(text)
      params = { q: text, format: "jsonv2", featureType: "settlement", addressdetails: 1, limit: 1,
                 "accept-language": @language || "en" }
      @place_http.get(@urls[:places], params: params).map do |place|
        south, north, west, east = place.fetch("boundingbox").map { |degrees| Float(degrees) }
        { name: place.fetch("name"), kind: place["addresstype"], country: place.dig("address", "country_code")&.upcase,
          latitude: Float(place.fetch("lat")), longitude: Float(place.fetch("lon")),
          radius: distance([south, west], [north, east]) / 2 }
      end
    rescue KeyError, NoMethodError, TypeError, ArgumentError => e
      raise ProviderError, "OpenStreetMap answer not understood (#{e.class})"
    end

    def overpass(query)
      answer = @http.get(@urls[:hotels], params: { data: "[out:json][timeout:50];\n#{query}" })
      # Overpass reports a search that it gave up on with status 200 and part of the answer.
      raise ProviderError, answer["remark"].to_s[0, 200] if answer["remark"].to_s.include?("error")

      answer.fetch("elements").map do |place|
        place.merge("tags" => place.fetch("tags").transform_keys(&:to_sym))
      end
    rescue KeyError, NoMethodError => e
      raise ProviderError, "OpenStreetMap answer not understood (#{e.class})"
    end

    def lodging(place, center)
      tags = place["tags"]
      latitude, longitude = point(place)
      website = tags[:website] || tags[:"contact:website"]
      { id: "#{place["type"]}/#{place["id"]}", name: tags[:name], name_en: tags[:"name:en"], kind: tags[:tourism],
        latitude: latitude, longitude: longitude, distance: distance(center, [latitude, longitude]),
        address: address(tags), stars: tags[:stars].to_s[/\A[1-7]/]&.to_i, rooms: tags[:rooms].to_s[/\A\d+\z/]&.to_i,
        phone: tags[:phone] || tags[:"contact:phone"], email: tags[:email] || tags[:"contact:email"],
        # Anyone can edit OpenStreetMap: never pass on something like a javascript: link.
        website: website&.match?(%r{\Ahttps?://}i) ? website : nil }
    end

    def address(tags)
      return tags[:"addr:full"] if tags[:"addr:full"]

      street = tags.values_at(:"addr:housenumber", :"addr:street").compact.join(" ")
      area = tags.values_at(:"addr:subdistrict", :"addr:district", :"addr:city", :"addr:province", :"addr:postcode")
      presence([presence(street), *area].compact.join(", "))
    end

    def point(place) = (place["center"] || place).fetch_values("lat", "lon")

    def distance(from, to)
      lat1, lon1, lat2, lon2 = [*from, *to].map { |degrees| degrees * Math::PI / 180 }
      a = (Math.sin((lat2 - lat1) / 2)**2) + (Math.cos(lat1) * Math.cos(lat2) * (Math.sin((lon2 - lon1) / 2)**2))
      (2 * 6_371_000 * Math.asin(Math.sqrt(a))).round
    end

    def coordinate(value, limit)
      return value.to_f if value.is_a?(Numeric) && value.abs <= limit

      invalid!("latitude and longitude must be numbers in degrees, got #{value.inspect}")
    end

    # Text for a quoted Overpass regular expression: it must not be able to end the string or change the query.
    def pattern(text)
      text.gsub(/[[:cntrl:]]/, " ").gsub(/[.*+?^${}()|\[\]\\]/) { "\\#{_1}" }.gsub(/["\\]/) { "\\#{_1}" }
    end

    def presence(text) = text.to_s.empty? ? nil : text
  end
end
