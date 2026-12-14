require 'spec_helper'
require 'tmpdir'
require_relative '../lib/track_catalog'

describe TrackCatalog do
  around do |example|
    Dir.mktmpdir do |dir|
      ENV['CATALOG_PATH'] = File.join(dir, 'tracks.sqlite3')
      TrackCatalog.reset!
      example.run
      TrackCatalog.reset!
      ENV.delete('CATALOG_PATH')
    end
  end

  it 'upserts a track and reads it back' do
    TrackCatalog.upsert(
      youtube_id: 'NrgmdOz227I',
      title: 'Yesterday (Remastered 2009)',
      artist: 'The Beatles',
      album: 'Help!',
      duration: 126,
      path: '/tmp/NrgmdOz227I.mp3'
    )

    track = TrackCatalog.find('NrgmdOz227I')
    expect(track['title']).to eq('Yesterday (Remastered 2009)')
    expect(track['artist']).to eq('The Beatles')
    expect(track['album']).to eq('Help!')
    expect(TrackCatalog.all.map { |row| row['youtube_id'] }).to eq(['NrgmdOz227I'])
  end

  it 'updates an existing youtube id instead of duplicating it' do
    TrackCatalog.upsert(youtube_id: 'NrgmdOz227I', title: 'Old', artist: 'Someone')
    TrackCatalog.upsert(youtube_id: 'NrgmdOz227I', title: 'Yesterday', artist: 'The Beatles', album: 'Help!')

    expect(TrackCatalog.all.length).to eq(1)
    expect(TrackCatalog.find('NrgmdOz227I')['artist']).to eq('The Beatles')
    expect(TrackCatalog.find('NrgmdOz227I')['album']).to eq('Help!')
  end

  it 'persists jellyfin_path on upsert' do
    TrackCatalog.upsert(youtube_id: 'NrgmdOz227I', title: 'Yesterday')
    TrackCatalog.upsert(
      youtube_id: 'NrgmdOz227I',
      title: 'Yesterday',
      jellyfin_path: '/mnt/media/music/The Beatles/Help!/Yesterday [NrgmdOz227I].mp3'
    )
    expect(TrackCatalog.find('NrgmdOz227I')['jellyfin_path']).to include('The Beatles/Help!')
  end
end
