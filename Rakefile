require 'resque'
require 'resque/tasks'
require_relative 'jobs/audio_extract_job'
require_relative 'jobs/audio_play_job'
require_relative 'jobs/search_job'

task :environment do
  Encoding.default_external = Encoding::UTF_8
  Encoding.default_internal = Encoding::UTF_8
  require_relative 'lib/app_env'
  AppEnv.load!
  require 'resque'
  Resque.redis = ENV['REDIS_URL'] || 'redis://127.0.0.1:6379'
end

task 'resque:setup' => :environment

namespace :jellyfin do
  desc 'Move leftover YouTube/ files into artist folders under JELLYFIN_MUSIC_ROOT'
  task flatten_namespace: :environment do
    require_relative 'lib/jellyfin_publisher'
    require_relative 'lib/track_catalog'
    moves = JellyfinPublisher.relocate_namespace
    moves.each do |move|
      puts "#{move['from']} -> #{move['to']}"
      next if move['youtube_id'].to_s.empty?

      track = TrackCatalog.find(move['youtube_id'])
      next unless track

      TrackCatalog.upsert(track.merge('jellyfin_path' => move['to']))
    end
    JellyfinPublisher.refresh_library
    puts "moved #{moves.length} file(s)"
  end
end
