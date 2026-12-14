require 'spec_helper'
require 'json'
require 'tmpdir'
require_relative '../lib/youtube_extract'

describe YoutubeExtract do
  describe '.parse_info' do
    it 'maps yt-dlp music fields onto catalog attributes' do
      item = {
        'id' => 'NrgmdOz227I',
        'title' => 'Yesterday (Remastered 2009)',
        'track' => 'Yesterday (Remastered 2009)',
        'artist' => 'The Beatles',
        'album' => 'Help!',
        'channel' => 'The Beatles',
        'duration' => 126,
        'duration_string' => '2:06',
        'thumbnail' => 'https://i.ytimg.com/vi/NrgmdOz227I/maxresdefault.jpg',
        'webpage_url' => 'https://www.youtube.com/watch?v=NrgmdOz227I',
        'description' => 'Provided to YouTube by Universal Music Group'
      }

      result = YoutubeExtract.parse_info(item)
      expect(result['youtube_id']).to eq('NrgmdOz227I')
      expect(result['title']).to eq('Yesterday (Remastered 2009)')
      expect(result['artist']).to eq('The Beatles')
      expect(result['album']).to eq('Help!')
      expect(result['channel']).to eq('The Beatles')
      expect(result['duration']).to eq(126)
    end

    it 'falls back to channel when artist is missing' do
      result = YoutubeExtract.parse_info('id' => 'abc', 'title' => 'Live clip', 'channel' => 'SomeUploader')
      expect(result['artist']).to eq('SomeUploader')
      expect(result['title']).to eq('Live clip')
    end

    it 'reads info json as UTF-8' do
      Dir.mktmpdir do |dir|
        ENV['MEDIA_DIR'] = dir
        File.write(File.join(dir, 'NrgmdOz227I.info.json'), '{"id":"NrgmdOz227I","title":"Yesterday","description":"\u2117 2009"}', encoding: 'UTF-8')
        result = YoutubeExtract.parse_info_file('NrgmdOz227I')
        expect(result['description']).to include('2009')
      end
    ensure
      ENV.delete('MEDIA_DIR')
    end
  end

  describe '.download' do
    it 'invokes yt-dlp with embed, sidecar json, and a watch URL' do
      Dir.mktmpdir do |dir|
        ENV['MEDIA_DIR'] = dir
        status = instance_double(Process::Status, success?: true)
        info = { 'id' => 'NrgmdOz227I', 'title' => 'Yesterday', 'artist' => 'The Beatles', 'album' => 'Help!' }
        File.write(File.join(dir, 'NrgmdOz227I.info.json'), JSON.dump(info))

        expect(Open3).to receive(:capture3).with(*YoutubeExtract.yt_dlp_command('NrgmdOz227I')).and_return(['', '', status])

        result = YoutubeExtract.download('NrgmdOz227I')
        expect(result['path']).to eq(File.join(dir, 'NrgmdOz227I.mp3'))
        expect(result['artist']).to eq('The Beatles')
        expect(result['album']).to eq('Help!')
        expect(YoutubeExtract.yt_dlp_command('NrgmdOz227I')).to include('--embed-metadata', '--embed-thumbnail', '--write-info-json')
      end
    ensure
      ENV.delete('MEDIA_DIR')
    end

    it 'rejects an invalid youtube id without shelling out' do
      expect(Open3).not_to receive(:capture3)
      expect { YoutubeExtract.download('bad id') }.to raise_error(ArgumentError, /invalid youtube id/)
    end

    it 'raises when yt-dlp exits non-zero' do
      status = instance_double(Process::Status, success?: false)
      expect(Open3).to receive(:capture3).and_return(['', 'boom', status])
      expect { YoutubeExtract.download('NrgmdOz227I') }.to raise_error(/yt-dlp extract failed: boom/)
    end
  end
end
