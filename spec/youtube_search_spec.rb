require 'spec_helper'
require_relative '../lib/youtube_search'

describe YoutubeSearch do
  describe '.parse_entry' do
    it 'maps yt-dlp flat-playlist fields to the search result shape' do
      item = {
        'id' => 'NrgmdOz227I',
        'title' => 'Yesterday (Remastered 2009)',
        'description' => 'Provided to YouTube by Universal Music Group',
        'duration' => 126,
        'duration_string' => '2:06',
        'channel' => 'The Beatles',
        'uploader' => 'The Beatles',
        'view_count' => 83180176,
        'url' => 'https://www.youtube.com/watch?v=NrgmdOz227I',
        'thumbnails' => [
          {'url' => 'https://i.ytimg.com/vi/NrgmdOz227I/hqdefault.jpg', 'height' => 202, 'width' => 360},
          {'url' => 'https://i.ytimg.com/vi/NrgmdOz227I/hq720.jpg', 'height' => 404, 'width' => 720}
        ]
      }

      result = YoutubeSearch.parse_entry(item)

      expect(result[:id]).to eq('NrgmdOz227I')
      expect(result[:fulltitle]).to eq('Yesterday (Remastered 2009)')
      expect(result[:title]).to eq('Yesterday (Remastered 2009)')
      expect(result[:thumbnail]).to eq('https://i.ytimg.com/vi/NrgmdOz227I/hq720.jpg')
      expect(result[:duration]).to eq(126)
      expect(result[:duration_string]).to eq('2:06')
      expect(result[:channel]).to eq('The Beatles')
      expect(result[:uploader]).to eq('The Beatles')
      expect(result[:description]).to include('Universal Music Group')
      expect(result[:view_count]).to eq(83180176)
      expect(result[:url]).to eq('https://www.youtube.com/watch?v=NrgmdOz227I')
    end

    it 'falls back to the standard YouTube thumbnail when none is present' do
      result = YoutubeSearch.parse_entry('id' => 'abc', 'title' => 'Nope')
      expect(result[:thumbnail]).to eq('https://i.ytimg.com/vi/abc/hqdefault.jpg')
    end
  end

  describe '.search' do
    it 'invokes yt-dlp with an argv list and parses newline-delimited JSON' do
      json = [
        {'id' => 'aaa', 'title' => 'One', 'thumbnails' => [{'url' => 'http://img/a'}]}.to_json,
        {'id' => 'bbb', 'title' => 'Two', 'thumbnail' => 'http://img/b'}.to_json
      ].join("\n")
      status = instance_double(Process::Status, success?: true)

      expect(Open3).to receive(:capture3).with(
        'yt-dlp',
        'ytsearch2:beatles',
        '--dump-json',
        '--flat-playlist',
        '--skip-download',
        '--no-warnings'
      ).and_return([json, '', status])

      results = YoutubeSearch.search('beatles', limit: 2)

      expect(results.map { |r| r[:id] }).to eq(%w[aaa bbb])
      expect(results.map { |r| r[:fulltitle] }).to eq(%w[One Two])
      expect(results[0][:thumbnail]).to eq('http://img/a')
      expect(results[1][:thumbnail]).to eq('http://img/b')
    end

    it 'raises when yt-dlp exits non-zero' do
      status = instance_double(Process::Status, success?: false)
      expect(Open3).to receive(:capture3).and_return(['', 'boom', status])
      expect { YoutubeSearch.search('x') }.to raise_error(/yt-dlp search failed: boom/)
    end
  end
end
