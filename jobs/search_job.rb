require 'redis'
require 'excon'
require 'json'
require_relative '../lib/youtube_search'

class SearchJob
  @queue = :search
  APP_HOST = ENV['APP_HOST'] || 'http://barchord.app'
  CONTEXT = ENV['CONTEXT'] || 'default'

  def self.perform(term)
    puts "got search term request: #{term}"
    results = YoutubeSearch.search(term)
    pp results
    Excon.post("#{APP_HOST}/api/search",
    body: URI.encode_www_form(context: CONTEXT, q: term, results: results.to_json) )
  end
end
