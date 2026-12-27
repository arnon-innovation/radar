# Build from the root of the repository, because the app uses the gem next to it:
#   docker build -f web/Dockerfile -t radar-web .
FROM ruby:3.4.13-slim AS base
WORKDIR /app/web
ENV RAILS_ENV=production BUNDLE_DEPLOYMENT=1 BUNDLE_PATH=/usr/local/bundle BUNDLE_WITHOUT=development:test

FROM base AS build
RUN apt-get update -qq && apt-get install --no-install-recommends -y build-essential libyaml-dev pkg-config
COPY travel_radar /app/travel_radar
COPY web/Gemfile web/Gemfile.lock web/.ruby-version ./
RUN bundle install && rm -rf /usr/local/bundle/ruby/*/cache
COPY web .
RUN SECRET_KEY_BASE_DUMMY=1 bin/rails assets:precompile

FROM base
RUN useradd --uid 1000 --create-home rails
COPY --from=build /usr/local/bundle /usr/local/bundle
COPY --from=build /app /app
RUN mkdir -p log storage tmp && chown -R rails:rails log storage tmp

# A search holds a thread for up to 25 seconds, so allow more of them than the 3 of Puma.
ENV PORT=3000 RAILS_MAX_THREADS=10
EXPOSE 3000
# Mount a disk at /app/web/storage for the count of searches and the airport list. There is no VOLUME line, because some
# hosts do not build an image that has one. The entrypoint starts as root and switches to user 1000.
ENTRYPOINT ["/app/web/bin/docker-entrypoint"]
CMD ["sh", "-c", "bin/rails db:prepare && exec bundle exec puma"]
