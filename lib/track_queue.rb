require 'resque'
require_relative '../jobs/audio_extract_job'

class TrackQueue
  QUEUE = :extract

  def self.enqueue(track)
    track = stringify_keys(track)
    id = track['id'].to_s
    unless id.match?(YoutubeExtract::YOUTUBE_ID)
      raise ArgumentError, 'invalid youtube id'
    end

    name = track['fulltitle'] || track['title']
    img = track['thumbnail'] || track['img']
    payload = {
      'id' => id,
      'fulltitle' => name,
      'thumbnail' => img
    }

    if queued?(id) || working?(id)
      return { duplicate: true, track: payload.merge('status' => 'queued'), queue: snapshot }
    end

    Resque.enqueue(AudioExtractJob, id, nil, name, img)
    { duplicate: false, track: payload.merge('status' => 'queued'), queue: snapshot }
  end

  def self.snapshot
    { queued: queued, working: working }
  end

  def self.queued
    jobs_to_tracks(queued_jobs, 'queued')
  end

  def self.working
    jobs_to_tracks(working_jobs, 'working')
  end

  def self.queued?(id)
    queued.any? { |track| track['id'] == id }
  end

  def self.working?(id)
    working.any? { |track| track['id'] == id }
  end

  def self.queued_jobs
    size = Resque.size(QUEUE)
    return [] if size.zero?

    jobs = Resque.peek(QUEUE.to_s, 0, size)
    jobs = [jobs] if size == 1
    Array(jobs).compact
  end

  def self.working_jobs
    Resque.working.filter_map do |worker|
      payload = (worker.job || {})['payload'] || (worker.job || {})[:payload]
      next unless payload
      next unless payload['class'] == 'AudioExtractJob' || payload[:class] == 'AudioExtractJob'
      payload
    end
  end

  def self.jobs_to_tracks(jobs, status)
    jobs.map { |job| job_to_track(job, status) }
  end

  def self.job_to_track(job, status)
    args = job['args'] || job[:args] || []
    {
      'id' => args[0],
      'fulltitle' => args[2],
      'thumbnail' => args[3],
      'status' => status
    }
  end

  def self.stringify_keys(track)
    return {} unless track
    track.each_with_object({}) do |(key, value), memo|
      memo[key.to_s] = value
    end
  end
end
