require "net/http"
require "json"

# Reads rows from a Socrata open-data endpoint (the JSON "resource" API), one
# request at a time with a pause between pages. Any failure raises
# Socrata::Error, so an importer never works from a partial read.
module Bottles
  module Reference
    class Socrata
      class Error < StandardError; end

      PAGE_SIZE = 10_000
      # A page that never ends would mean the endpoint ignores $offset.
      MAX_PAGES = 50

      def initialize(pause: 0.5, open_timeout: 15, read_timeout: 90)
        @pause = pause
        @open_timeout = open_timeout
        @read_timeout = read_timeout
      end

      # One request. Returns the parsed array of row hashes.
      def get(url, params = {})
        uri = URI(url)
        uri.query = URI.encode_www_form(params)
        response = Net::HTTP.start(uri.host, uri.port, use_ssl: true,
                                   open_timeout: @open_timeout, read_timeout: @read_timeout) do |http|
          http.get(uri.request_uri, "Accept" => "application/json", "User-Agent" => "reference-list-import")
        end
        raise Error, "#{uri.host} answered #{response.code}" unless response.is_a?(Net::HTTPSuccess)

        rows = JSON.parse(response.body)
        raise Error, "#{uri.host} did not return a list of rows" unless rows.is_a?(Array)

        rows
      rescue Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, EOFError,
             Net::ProtocolError, JSON::ParserError => e
        raise Error, "#{uri&.host}: #{e.class}: #{e.message.to_s.first(200)}"
      end

      # Every row, read page by page in a stable order. order is required: an
      # unordered Socrata query can repeat or skip rows between pages.
      def all(url, params, order:, page_size: PAGE_SIZE)
        rows = []
        MAX_PAGES.times do |page|
          sleep(@pause) if page.positive? && @pause.positive?
          batch = get(url, params.merge("$order" => order, "$limit" => page_size, "$offset" => page * page_size))
          rows.concat(batch)
          return rows if batch.size < page_size
        end
        raise Error, "#{URI(url).host} returned more than #{MAX_PAGES} pages"
      end
    end
  end
end
