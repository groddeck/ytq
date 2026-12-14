require 'spec_helper'
require_relative '../lib/track_queue'

describe TrackQueue do
  let(:track) do
    { id: 'NrgmdOz227I', fulltitle: 'Yesterday', thumbnail: 'http://img/a' }
  end

  describe '.enqueue' do
    it 'enqueues an extract job and returns the snapshot' do
      allow(TrackQueue).to receive(:queued?).and_return(false)
      allow(TrackQueue).to receive(:working?).and_return(false)
      expect(Resque).to receive(:enqueue).with(AudioExtractJob, 'NrgmdOz227I', nil, 'Yesterday', 'http://img/a')
      allow(TrackQueue).to receive(:snapshot).and_return(
        queued: [{ 'id' => 'NrgmdOz227I', 'fulltitle' => 'Yesterday', 'thumbnail' => 'http://img/a', 'status' => 'queued' }],
        working: []
      )

      result = TrackQueue.enqueue(track)

      expect(result[:duplicate]).to eq(false)
      expect(result[:track]['id']).to eq('NrgmdOz227I')
      expect(result[:queue][:queued].first['id']).to eq('NrgmdOz227I')
    end

    it 'does not enqueue a video already waiting or working' do
      queued_job = { 'class' => 'AudioExtractJob', 'args' => ['NrgmdOz227I', nil, 'Yesterday', 'http://img/a'] }
      allow(TrackQueue).to receive(:queued_jobs).and_return([queued_job])
      allow(TrackQueue).to receive(:working_jobs).and_return([])
      expect(Resque).not_to receive(:enqueue)

      result = TrackQueue.enqueue(track)

      expect(result[:duplicate]).to eq(true)
    end

    it 'rejects an invalid youtube id' do
      expect { TrackQueue.enqueue(id: 'not-an-id') }.to raise_error(ArgumentError, /invalid youtube id/)
    end
  end

  describe '.queued_jobs' do
    it 'wraps a single peeked job into an array' do
      job = { 'class' => 'AudioExtractJob', 'args' => ['NrgmdOz227I', nil, 'Yesterday', 'http://img/a'] }
      allow(Resque).to receive(:size).with(:extract).and_return(1)
      allow(Resque).to receive(:peek).with('extract', 0, 1).and_return(job)

      expect(TrackQueue.queued_jobs).to eq([job])
    end
  end
end
