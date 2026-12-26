# frozen_string_literal: true

# Asks for each platform key without showing it and saves it in .env. Enter alone keeps the current value.
require "io/console"

file = ARGV.first || File.expand_path("../.env", __dir__)
abort "Run this in a terminal: it has to wait for you to paste a key." unless $stdin.tty?

{ "DUFFEL_ACCESS_TOKEN" => "Duffel (flights)", "LITEAPI_API_KEY" => "LiteAPI (hotels)",
  "TRAVELPAYOUTS_TOKEN" => "Travelpayouts", "SERPAPI_API_KEY" => "SerpApi" }.each do |name, label|
  key = $stdin.getpass("#{label} key, or Enter to skip: ").to_s.strip
  next puts("  skipped") if key.empty?

  lines = File.exist?(file) ? File.readlines(file, chomp: true) : []
  lines.reject! { |line| line.start_with?("#{name}=") }
  File.write(file, "#{(lines << "#{name}=#{key}").join("\n")}\n", perm: 0o600)
  puts "  saved (#{key.size} characters)"
end
