Encoding.default_external = Encoding::UTF_8
Encoding.default_internal = Encoding::UTF_8

require 'sinatra'
require 'resque'
require 'json'
require 'redis'
require_relative 'lib/app_env'
AppEnv.load!
require_relative 'lib/youtube_search'
require_relative 'lib/track_queue'
require_relative 'lib/track_catalog'
require 'sinatra/cookies'

set :port, 5300
set :bind, '0.0.0.0'
set :host_authorization, { permitted_hosts: [] } # allow LAN and Tailscale hostnames (tailnet-only via Serve)

Resque.redis = ENV['REDIS_URL'] || 'redis://127.0.0.1:6379'

class Search
  def self.searches
    @searches ||= {}
  end

  def self.search(term, context, limit: 10)
    puts "searching youtube via yt-dlp for: #{term}"
    result = YoutubeSearch.search(term, limit: limit)
    puts "got result: #{result}"
    result.to_json
  end
end

class Playlist
  def self.playlist
    @playlist ||= []
  end

  def self.nowplaying
    @nowplaying ||= []
  end

  def self.nowplaying=(np)
    @playlist.shift
    @nowplaying = np
  end
end

get '/api/skip' do
  `pkill -f mplayer`
end

get '/admin' do
  send_file File.expand_path('admin.html', settings.public_folder)
end

get '/' do
  send_file File.expand_path('index.html', settings.public_folder)
end

get '/context' do
  send_file File.expand_path('context.html', settings.public_folder)
end

get '/api/play/:yt_id' do
  content_type :json
  enqueue_track('id' => params[:yt_id], 'fulltitle' => params[:name], 'thumbnail' => params[:img])
end

post '/api/queue' do
  content_type :json
  enqueue_track(json_body.merge(params))
end

get '/api/search' do
  content_type :json
  term = params[:q].to_s.strip
  halt 400, {error: 'missing q'}.to_json if term.empty?

  puts "passing search param to search module: #{term}"
  Search.search(term, cookies[:context], limit: params[:limit] || 10)
rescue => e
  halt 502, {error: e.message}.to_json
end

post '/api/search' do
  puts "got post of search results"
  term = params[:q]
  results = params[:results]
  puts "got term: #{term}"
  p results
  Search.searches[term] = results
end

post '/api/nowplaying' do
  puts "got nowplaying call with: #{params}"
  payload = [{fulltitle: params[:fulltitle], id: params[:id], img: params[:img]}]
  puts "payload is: #{payload}"
  Playlist.nowplaying = payload
  'ok'
end

post '/api/playlist' do
  payload = {fulltitle: params[:fulltitle], id: params[:id], img: params[:img]}
  Playlist.playlist << payload
  'ok'
end

# def queue
#   res = Excon.get("#{QUEUE_HOST}/messages.json")
#   if res && res.body
#     msg = JSON.parse(res.body)
#     msg.select{ |track| track['topic'] == 'extract' }.map{ |track| track['body'] }.map{ |track| track.slice('fulltitle', 'id', 'img') }
#   else
#     []
#   end
# end

get '/api/queue' do
  content_type :json
  TrackQueue.snapshot.to_json
rescue Redis::BaseError
  halt 503, { error: 'queue unavailable' }.to_json
end

get '/api/tracks' do
  content_type :json
  TrackCatalog.all.to_json
end

get '/tracks/:yt_id/remove' do
  content_type :json
  halt 501, { error: 'remove is not wired to the local queue yet' }.to_json
end

helpers do
  def json_body
    raw = request.body.read
    request.body.rewind
    return {} if raw.to_s.strip.empty?
    JSON.parse(raw)
  rescue JSON::ParserError
    {}
  end

  def enqueue_track(track)
    result = TrackQueue.enqueue(track)
    status result[:duplicate] ? 200 : 201
    result.to_json
  rescue ArgumentError => e
    halt 400, { error: e.message }.to_json
  rescue Redis::BaseError
    halt 503, { error: 'queue unavailable' }.to_json
  end
end
