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
      expect(BeetsTagger).to receive(:tag).with(attrs).and_return(attrs)
      expect(TrackCatalog).to receive(:upsert).with(attrs).and_return(row)
      expect(JellyfinPublisher).to receive(:publish).with(hash_including(row)).and_return('/mnt/media/music/The Beatles/Unknown Album/Yesterday [NrgmdOz227I].mp3')
      expect(TrackCatalog).to receive(:upsert).with(hash_including('jellyfin_path' => '/mnt/media/music/The Beatles/Unknown Album/Yesterday [NrgmdOz227I].mp3'))
      AudioExtractJob.perform('NrgmdOz227I', nil, 'Yesterday', 'http://img/a')
    end

    it 'passes MusicBrainz year and track through to the publisher on a match' do
      attrs = {
        'youtube_id' => 'NrgmdOz227I',
        'title' => 'Yesterday (Remastered 2009)',
        'artist' => 'The Beatles',
        'album' => 'Help!',
        'path' => '/tmp/NrgmdOz227I.mp3'
      }
      tagged = attrs.merge(
        'title' => 'Yesterday',
        'year' => 1965,
        'track' => 13,
        'disc' => 1
      )
      row = tagged.merge('extracted_at' => '2026-12-13T00:00:00Z')
      expect(YoutubeExtract).to receive(:download).with('NrgmdOz227I').and_return(attrs)
      expect(BeetsTagger).to receive(:tag).with(attrs).and_return(tagged)
      expect(TrackCatalog).to receive(:upsert).with(tagged).and_return(row)
      expect(JellyfinPublisher).to receive(:publish).with(hash_including(
        'year' => 1965,
        'track' => 13,
        'title' => 'Yesterday'
      )).and_return('/mnt/media/music/The Beatles/Help! (1965)/13 - Yesterday.mp3')
      expect(TrackCatalog).to receive(:upsert).with(hash_including(
        'jellyfin_path' => '/mnt/media/music/The Beatles/Help! (1965)/13 - Yesterday.mp3'
      ))
      AudioExtractJob.perform('NrgmdOz227I', nil, 'Yesterday (Remastered 2009)', 'http://img/a')
    end
  end
end
