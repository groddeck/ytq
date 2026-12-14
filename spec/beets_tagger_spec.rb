require 'spec_helper'
require 'json'
require 'tmpdir'
require 'rbconfig'
require_relative '../lib/beets_tagger'

describe BeetsTagger do
  let(:attrs) do
    {
      'path' => @mp3_path,
      'youtube_id' => 'NrgmdOz227I',
      'title' => 'Yesterday (Remastered 2009)',
      'artist' => 'The Beatles',
      'album' => 'Help!',
      'duration' => 126
    }
  end

  let(:match_payload) do
    {
      'matched' => true,
      'distance' => 0.05,
      'artist' => 'The Beatles',
      'album' => 'Help!',
      'year' => 1965,
      'track' => 13,
      'disc' => 1,
      'disc_total' => 1,
      'title' => 'Yesterday',
      'mb_trackid' => 'mb-track',
      'mb_albumid' => 'mb-album'
    }
  end

  around do |example|
    keys = %w[YTQ_BEETS YTQ_BEETS_PYTHON YTQ_BEETS_TIMEOUT YTQ_BEETS_DIR YTQ_BEETS_HELPER YTQ_BEETS_CONFIG]
    saved = keys.map { |key| [key, ENV[key]] }
    Dir.mktmpdir do |dir|
      @mp3_path = File.join(dir, 'NrgmdOz227I.mp3')
      File.write(@mp3_path, 'fake-mp3')
      ENV['YTQ_BEETS'] = '1'
      ENV['YTQ_BEETS_PYTHON'] = RbConfig.ruby
      example.run
    end
    saved.each do |key, value|
      value.nil? ? ENV.delete(key) : ENV[key] = value
    end
  end

  def stub_helper(source)
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'helper.rb')
      File.write(path, source)
      ENV['YTQ_BEETS_HELPER'] = path
      yield
    end
  end

  describe '.tag' do
    it 'merges canonical tags from a confident match' do
      stub_helper("puts #{match_payload.to_json.inspect}\n") do
        result = BeetsTagger.tag(attrs)

        expect(result['title']).to eq('Yesterday')
        expect(result['artist']).to eq('The Beatles')
        expect(result['album']).to eq('Help!')
        expect(result['year']).to eq(1965)
        expect(result['track']).to eq(13)
        expect(result['disc']).to eq(1)
        expect(result['mb_trackid']).to eq('mb-track')
        expect(result['path']).to eq(@mp3_path)
      end
    end

    it 'leaves attrs unchanged when the helper reports no match' do
      stub_helper(%(puts '{"matched":false,"reason":"no confident MusicBrainz match"}'\n)) do
        expect(BeetsTagger.tag(attrs)).to eq(attrs)
      end
    end

    it 'leaves attrs unchanged on bad JSON' do
      stub_helper("puts 'not-json'\n") do
        expect(BeetsTagger.tag(attrs)).to eq(attrs)
      end
    end

    it 'leaves attrs unchanged when the helper is missing' do
      ENV['YTQ_BEETS_HELPER'] = '/tmp/ytq-missing-beets-tag.py'
      expect(BeetsTagger.tag(attrs)).to eq(attrs)
    end

    it 'leaves attrs unchanged when the python interpreter is missing' do
      ENV['YTQ_BEETS_PYTHON'] = '/tmp/ytq-missing-python'
      expect(BeetsTagger.tag(attrs)).to eq(attrs)
    end

    it 'does not invoke the helper when tagging is disabled' do
      ENV['YTQ_BEETS'] = '0'
      expect(Open3).not_to receive(:popen3)
      expect(BeetsTagger.tag(attrs)).to eq(attrs)
    end

    it 'falls back on timeout and kills the hanging helper' do
      stub_helper("trap('TERM', 'IGNORE')\nsleep 30\n") do
        ENV['YTQ_BEETS_TIMEOUT'] = '1'
        started = Time.now
        result = BeetsTagger.tag(attrs)
        elapsed = Time.now - started

        expect(result).to eq(attrs)
        expect(elapsed).to be < 5
      end
    end
  end
end
