require_relative '../lib/youtube_extract'
require_relative '../lib/track_catalog'
require_relative '../lib/jellyfin_publisher'
require_relative '../lib/beets_tagger'

class AudioExtractJob
  @queue = :extract

  def self.perform(youtube_id, _who = nil, _name = nil, _img = nil)
    puts "extracting #{youtube_id}"
    attrs = YoutubeExtract.download(youtube_id)
    tagged = BeetsTagger.tag(attrs)
    row = TrackCatalog.upsert(tagged)
    remote = JellyfinPublisher.publish(row.merge(tagged))
    TrackCatalog.upsert(row.merge('jellyfin_path' => remote))
  end
end
