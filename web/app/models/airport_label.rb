# How an airport is written in the form, "สุวรรณภูมิ (BKK)", and how that is read back.
module AirportLabel
  PREFIX = /\Aท่าอากาศยาน(นานาชาติ)?\s*/

  module_function

  def text(airport) = "#{name(airport)} (#{airport.iata_code})"
  def name(airport) = (airport.local_name || airport.name).sub(PREFIX, "").presence || airport.name

  # Someone who does not pick from the list gets the best match, which the form then shows.
  def find(text)
    return if text.blank?

    code = text[/\(([A-Za-z]{3})\)\s*\z/, 1]
    (code && TravelRadar.directory.airport(code)) || TravelRadar.directory.airports(text).first
  end
end
