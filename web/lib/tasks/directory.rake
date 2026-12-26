namespace :directory do
  desc "Download the airport list and the Thai names ahead of the first visitor (up to a minute)"
  task download: :environment do
    airports = TravelRadar.directory.airports
    puts "#{airports.size} airports, #{airports.count(&:local_name)} with a Thai name"
    error = TravelRadar.directory.names_error
    abort "Some Thai names are missing (#{error.message}). Run bin/rails directory:download again." if error
  end
end
