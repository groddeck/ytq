require 'spec_helper'
require 'shellwords'
require_relative '../lib/jellyfin_publisher'

describe JellyfinPublisher do
  around do |example|
    keys = %w[JELLYFIN_MUSIC_ROOT JELLYFIN_SSH JELLYFIN_SSH_KEY]
    saved = keys.map { |key| [key, ENV[key]] }
    example.run
    saved.each do |key, value|
      value.nil? ? ENV.delete(key) : ENV[key] = value
    end
  end

  describe '.sanitize' do
    it 'strips path separators and quotes' do
      expect(JellyfinPublisher.sanitize("AC/DC: 'T.N.T.'")).to eq('AC-DC- T.N.T.')
    end
  end

  describe '.remote_path' do
    it 'places files under the shared artist/album library' do
      ENV['JELLYFIN_MUSIC_ROOT'] = '/mnt/media/music'
      path = JellyfinPublisher.remote_path(
        'youtube_id' => 'NrgmdOz227I',
        'title' => 'Yesterday (Remastered 2009)',
        'artist' => 'The Beatles',
        'album' => 'Help!'
      )
      expect(path).to eq('/mnt/media/music/The Beatles/Help!/Yesterday (Remastered 2009) [NrgmdOz227I].mp3')
    end

    it 'uses Lidarr-style Artist/Album (Year)/NN - Title.mp3 when tagged' do
      ENV['JELLYFIN_MUSIC_ROOT'] = '/mnt/media/music'
      path = JellyfinPublisher.remote_path(
        'youtube_id' => 'NrgmdOz227I',
        'title' => 'Yesterday',
        'artist' => 'The Beatles',
        'album' => 'Help!',
        'year' => 1965,
        'track' => 13
      )
      expect(path).to eq('/mnt/media/music/The Beatles/Help! (1965)/13 - Yesterday.mp3')
    end

    it 'pads single-digit track numbers' do
      ENV['JELLYFIN_MUSIC_ROOT'] = '/mnt/media/music'
      path = JellyfinPublisher.remote_path(
        'title' => 'Help!',
        'artist' => 'The Beatles',
        'album' => 'Help!',
        'year' => '1965',
        'track' => '1'
      )
      expect(path).to eq('/mnt/media/music/The Beatles/Help! (1965)/01 - Help!.mp3')
    end

    it 'keeps the YouTube filename when only year or only track is present' do
      ENV['JELLYFIN_MUSIC_ROOT'] = '/mnt/media/music'
      year_only = JellyfinPublisher.remote_path(
        'youtube_id' => 'NrgmdOz227I',
        'title' => 'Yesterday',
        'artist' => 'The Beatles',
        'album' => 'Help!',
        'year' => 1965
      )
      track_only = JellyfinPublisher.remote_path(
        'youtube_id' => 'NrgmdOz227I',
        'title' => 'Yesterday',
        'artist' => 'The Beatles',
        'album' => 'Help!',
        'track' => 13
      )
      expect(year_only).to eq('/mnt/media/music/The Beatles/Help!/Yesterday [NrgmdOz227I].mp3')
      expect(track_only).to eq('/mnt/media/music/The Beatles/Help!/Yesterday [NrgmdOz227I].mp3')
    end
  end

  describe '.publish' do
    it 'creates the remote dirs, rsyncs the file, and refreshes Jellyfin' do
      ENV['JELLYFIN_MUSIC_ROOT'] = '/mnt/media/music'
      track = {
        'youtube_id' => 'NrgmdOz227I',
        'title' => 'Yesterday',
        'artist' => 'The Beatles',
        'album' => 'Help!',
        'path' => __FILE__
      }
      allow(JellyfinPublisher).to receive(:mkdir_remote)
      allow(JellyfinPublisher).to receive(:rsync_file)
      allow(JellyfinPublisher).to receive(:refresh_library)

      remote = JellyfinPublisher.publish(track)

      expect(JellyfinPublisher).to have_received(:mkdir_remote).with('/mnt/media/music/The Beatles/Help!')
      expect(JellyfinPublisher).to have_received(:rsync_file).with(__FILE__, remote)
      expect(JellyfinPublisher).to have_received(:refresh_library)
    end
  end

  describe '.relocate_namespace' do
    it 'moves leftover YouTube/ files into artist folders' do
      ENV['JELLYFIN_MUSIC_ROOT'] = '/mnt/media/music'
      files = "/mnt/media/music/YouTube/The Beatles/Help!/Yesterday [NrgmdOz227I].mp3\n"
      allow(JellyfinPublisher).to receive(:mkdir_remote)
      allow(JellyfinPublisher).to receive(:run!) do |*_cmd, remote|
        remote.include?('-type f') ? files : ''
      end

      moves = JellyfinPublisher.relocate_namespace

      expect(moves).to eq([{
        'from' => '/mnt/media/music/YouTube/The Beatles/Help!/Yesterday [NrgmdOz227I].mp3',
        'to' => '/mnt/media/music/The Beatles/Help!/Yesterday [NrgmdOz227I].mp3',
        'youtube_id' => 'NrgmdOz227I'
      }])
      expect(JellyfinPublisher).to have_received(:mkdir_remote).with('/mnt/media/music/The Beatles/Help!')
    end
  end

  describe '.rsync_file' do
    it 'shell-escapes parentheses and brackets in the remote path' do
      ENV['JELLYFIN_SSH'] = 'ubuntu@jellyfin'
      ENV['JELLYFIN_SSH_KEY'] = File.expand_path('~/.ssh/ec2')
      remote = '/mnt/media/music/The Beatles/Help!/Yesterday (Remastered 2009) [NrgmdOz227I].mp3'
      expect(Open3).to receive(:capture3) do |*cmd|
        expect(cmd[0]).to eq('rsync')
        expect(cmd.last).to eq("ubuntu@jellyfin:#{Shellwords.escape(remote)}")
        ['', '', instance_double(Process::Status, success?: true)]
      end
      JellyfinPublisher.rsync_file('/tmp/a.mp3', remote)
    end
  end
end
