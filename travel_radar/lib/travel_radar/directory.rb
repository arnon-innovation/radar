# frozen_string_literal: true

require "csv"

module TravelRadar
  Airport = Data.define(:iata_code, :icao_code, :name, :city, :country, :latitude, :longitude, :size,
                        :scheduled_service, :keywords) { include Serializable }

  Airline = Data.define(:iata_code, :icao_code, :name, :country, :links) { include Serializable }

  # A place to stay, without prices. distance is in meters from the center of the search.
  Lodging = Data.define(:id, :name, :name_en, :kind, :latitude, :longitude, :distance, :address, :stars, :rooms,
                        :phone, :email, :website) { include Serializable }

  # Lists of airports, airlines and hotels from open data. No key and no quota, but no prices or availability.
  # Failures are raised as ProviderError.
  class Directory
    include QueryChecks

    ATTRIBUTION = {
      airports: "OurAirports (public domain)",
      airlines: "Wikidata (CC0)",
      hotels: "© OpenStreetMap contributors (ODbL), https://www.openstreetmap.org/copyright"
    }.freeze

    URLS = {
      airports: "https://davidmegginson.github.io/ourairports-data/airports.csv",
      airlines: "https://query.wikidata.org/sparql",
      hotels: "https://overpass-api.de/api/interpreter"
    }.freeze

    DAY = 86_400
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

    def initialize(cache_dir: FileCache.default_dir, timeout: 60, urls: {})
      @cache = FileCache.new(cache_dir)
      @http = HTTP.new(timeout: timeout)
      @urls = URLS.merge(urls)
    end

    # Airports with an IATA code, best match first. Finds codes, city codes (TYO), names and cities.
    def airports(text = nil, country: nil, scheduled_only: true)
      list = in_country(all_airports, country)
      list = list.select(&:scheduled_service) if scheduled_only
      search(list, text) { |a| [[a.iata_code, a.icao_code, *a.keywords], [a.city, a.name]] }
    end

    def airport(code) = all_airports.find { |airport| airport.iata_code == code.to_s.strip.upcase }

    # Best match first, then the best known.
    def airlines(text = nil, country: nil)
      search(in_country(all_airlines, country), text) { |a| [[a.iata_code, a.icao_code], [a.name]] }
    end

    # The best known airline using this code: small or former airlines can share it.
    def airline(code) = all_airlines.find { |airline| airline.iata_code == code.to_s.strip.upcase }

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
      @all_airports ||= @cache.fetch("airports/1", max_age: 30 * DAY) { download_airports }
                              .map { |airport| Airport.new(**airport) }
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

    def download_airlines
      answer = @http.get(@urls[:airlines], params: { query: AIRLINES_QUERY, format: "json" })
      rows = answer.fetch("results").fetch("bindings").map { |row| row.transform_values { |cell| cell["value"] } }
      raise ProviderError, "the airline list is empty" if rows.empty?

      rows.uniq { |row| row.values_at("airline", "iata") }.select { |row| row["iata"].match?(/\A[A-Z0-9]{2}\z/) }
          .map do |row|
            { iata_code: row["iata"], icao_code: row["icao"], name: row["name"], country: row["country"],
              links: row["links"].to_i }
          end.sort_by { |airline| [-airline[:links], airline[:name]] }
    rescue KeyError, NoMethodError => e
      raise ProviderError, "airline list not understood (#{e.class})"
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
