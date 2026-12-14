require 'spec_helper'

describe AudioExtractJob do
  describe '.perform' do
    it 'downloads, catalogs, and publishes to Jellyfin' do
      attrs = {
        'youtube_id' => 'NrgmdOz227I',
        'title' => 'Yesterday',
        'artist' => 'The Beatles',
        'path' => '/tmp/NrgmdOz227I.mp3'
      }
      row = attrs.merge('extracted_at' => '2026-12-13T00:00:00Z')
      expect(YoutubeExtract).to receive(:download).with('NrgmdOz227I').and_return(attrs)
      expect(TrackCatalog).to receive(:upsert).with(attrs).and_return(row)
      expect(JellyfinPublisher).to receive(:publish).with(row).and_return('/mnt/media/music/The Beatles/Unknown Album/Yesterday [NrgmdOz227I].mp3')
      expect(TrackCatalog).to receive(:upsert).with(hash_including('jellyfin_path' => '/mnt/media/music/The Beatles/Unknown Album/Yesterday [NrgmdOz227I].mp3'))
      AudioExtractJob.perform('NrgmdOz227I', nil, 'Yesterday', 'http://img/a')
    end
  end
end
