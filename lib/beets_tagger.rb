require 'json'
require 'open3'
require 'timeout'

# Best-effort MusicBrainz tagger. Runs script/beets_tag.py and, on a confident
# match, returns attrs with canonical artist/album/year/track. Any failure
# (disabled, missing helper, timeout, bad JSON, no match) returns the original
# attrs so the extract job can publish exactly as before.
class BeetsTagger
  DEFAULT_PYTHON = File.expand_path('~/.local/share/ytq/beets-venv/bin/python')
  DEFAULT_TIMEOUT = 90
  DEFAULT_BEETS_DIR = File.expand_path('~/.config/ytq-beets')
  DEFAULT_HELPER = File.expand_path('../script/beets_tag.py', __dir__)
  DEFAULT_CONFIG = File.expand_path('../script/beets/config.yaml', __dir__)
  DISABLED = %w[0 false no off].freeze

  def self.tag(attrs)
    attrs = stringify_keys(attrs)
    return attrs unless enabled?

    path = attrs['path'].to_s
    unless File.file?(path)
      warn 'beets tagging skipped: media file missing'
      return attrs
    end
    unless File.exist?(python)
      warn "beets tagging skipped: python missing at #{python}"
      return attrs
    end
    unless File.file?(helper_path)
      warn 'beets tagging skipped: helper missing'
      return attrs
    end

    payload = invoke(command_for(attrs))
    return attrs unless payload.is_a?(Hash)

    unless payload['matched']
      warn "beets tagging skipped: #{payload['reason'] || 'no match'}"
      return attrs
    end

    merge_match(attrs, payload)
  rescue StandardError => error
    warn "beets tagging skipped: #{error.class}: #{error.message}"
    attrs
  end

  def self.enabled?
    !DISABLED.include?(ENV.fetch('YTQ_BEETS', '1').to_s.strip.downcase)
  end

  def self.python
    ENV.fetch('YTQ_BEETS_PYTHON', DEFAULT_PYTHON)
  end

  def self.timeout_seconds
    Integer(ENV.fetch('YTQ_BEETS_TIMEOUT', DEFAULT_TIMEOUT))
  rescue ArgumentError, TypeError
    DEFAULT_TIMEOUT
  end

  def self.beets_dir
    ENV.fetch('YTQ_BEETS_DIR', DEFAULT_BEETS_DIR)
  end

  def self.helper_path
    ENV.fetch('YTQ_BEETS_HELPER', DEFAULT_HELPER)
  end

  def self.config_path
    ENV.fetch('YTQ_BEETS_CONFIG', DEFAULT_CONFIG)
  end

  def self.command_for(attrs)
    cmd = [
      python,
      helper_path,
      attrs['path'].to_s,
      '--artist', attrs['artist'].to_s,
      '--title', attrs['title'].to_s,
      '--album', attrs['album'].to_s,
      '--beets-dir', beets_dir,
      '--config', config_path
    ]
    cmd += ['--duration', attrs['duration'].to_s] if attrs['duration']
    cmd
  end

  def self.invoke(cmd)
    out, err, status = capture_with_timeout(cmd, timeout_seconds)
    if status.nil?
      return nil
    end
    unless status.success?
      warn "beets tagging skipped: helper exited #{status.exitstatus} #{err.to_s.strip}"
      return nil
    end

    line = out.to_s.each_line.map(&:strip).reject(&:empty?).last
    if line.to_s.empty?
      warn 'beets tagging skipped: empty helper output'
      return nil
    end

    JSON.parse(line)
  rescue JSON::ParserError => error
    warn "beets tagging skipped: bad JSON: #{error.message}"
    nil
  end

  def self.capture_with_timeout(cmd, seconds)
    stdin, stdout, stderr, wait_thr = Open3.popen3(*cmd)
    stdin.close
    begin
      Timeout.timeout(seconds) do
        out = stdout.read
        err = stderr.read
        [out, err, wait_thr.value]
      end
    rescue Timeout::Error
      warn "beets tagging skipped: timeout after #{seconds}s"
      kill_hanging(wait_thr.pid)
      begin
        wait_thr.value
      rescue StandardError
        nil
      end
      [nil, 'timeout', nil]
    ensure
      stdout.close unless stdout.closed?
      stderr.close unless stderr.closed?
    end
  end

  def self.kill_hanging(pid)
    Process.kill('TERM', pid)
    sleep 0.2
    Process.kill('KILL', pid)
  rescue Errno::ESRCH, Errno::EPERM
  end

  def self.merge_match(attrs, payload)
    {
      'title' => payload['title'],
      'artist' => payload['artist'],
      'album' => payload['album'],
      'year' => payload['year'],
      'track' => payload['track'],
      'disc' => payload['disc'],
      'disc_total' => payload['disc_total'],
      'mb_trackid' => payload['mb_trackid'],
      'mb_albumid' => payload['mb_albumid']
    }.each do |key, value|
      next if value.nil? || value.to_s.empty?
      attrs[key] = value
    end
    attrs
  end

  def self.stringify_keys(attrs)
    return {} unless attrs
    attrs.each_with_object({}) { |(key, value), memo| memo[key.to_s] = value }
  end
end
