require_relative '../lib/youtube_extract'
require_relative '../lib/track_catalog'
require_relative '../lib/jellyfin_publisher'

class AudioExtractJob
  @queue = :extract

  def self.perform(youtube_id, _who = nil, _name = nil, _img = nil)
    puts "extracting #{youtube_id}"
    attrs = YoutubeExtract.download(youtube_id)
    row = TrackCatalog.upsert(attrs)
    remote = JellyfinPublisher.publish(row)
    TrackCatalog.upsert(row.merge('jellyfin_path' => remote))
  end
end
