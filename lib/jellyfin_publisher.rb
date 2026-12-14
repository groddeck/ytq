require 'json'
require 'net/http'
require 'open3'
require 'shellwords'
require 'uri'

class JellyfinPublisher
  def self.publish(track)
    track = stringify_keys(track)
    local = track['path']
    raise ArgumentError, 'missing local media path' if local.to_s.empty?
    raise "media file missing: #{local}" unless File.exist?(local)

    remote_file = remote_path(track)
    remote_dir = File.dirname(remote_file)

    mkdir_remote(remote_dir)
    rsync_file(local, remote_file)
    refresh_library
    remote_file
  end

  def self.music_root
    ENV.fetch('JELLYFIN_MUSIC_ROOT', '/mnt/media/music')
  end

  def self.remote_path(track)
    track = stringify_keys(track)
    artist = sanitize(track['artist'] || track['channel'] || 'Unknown Artist')
    album = sanitize(track['album'] || 'Unknown Album')
    title = sanitize(track['title'] || track['fulltitle'] || track['youtube_id'])
    id = track['youtube_id'] || track['id']
    year = tagged_year(track)
    number = tagged_track(track)

    if year && number
      filename = format('%02d - %s.mp3', number, title)
      File.join(music_root, artist, "#{album} (#{year})", filename)
    else
      filename = "#{title} [#{id}].mp3"
      File.join(music_root, artist, album, filename)
    end
  end

  # Moves leftover files out of a bucket folder (historically YouTube/) into
  # the same artist/album layout Lidarr already uses under music_root.
  def self.relocate_namespace(namespace = 'YouTube')
    old_root = File.join(music_root, namespace)
    listing = run!(*ssh_command, "find #{Shellwords.escape(old_root)} -type f -name '*.mp3' 2>/dev/null || true")
    moves = []
    listing.each_line do |line|
      old_path = line.strip
      next if old_path.empty?

      relative = old_path.sub(%r{\A#{Regexp.escape(old_root)}/?}, '')
      new_path = File.join(music_root, relative)
      next if new_path == old_path

      mkdir_remote(File.dirname(new_path))
      run!(*ssh_command, "mv -- #{Shellwords.escape(old_path)} #{Shellwords.escape(new_path)}")
      youtube_id = old_path[/\[([A-Za-z0-9_-]+)\]\.mp3\z/, 1]
      moves << { 'from' => old_path, 'to' => new_path, 'youtube_id' => youtube_id }
    end
    run!(*ssh_command, "find #{Shellwords.escape(old_root)} -depth -type d -empty -delete 2>/dev/null || true")
    moves
  end

  def self.sanitize(value)
    name = value.to_s.strip
    name = 'Unknown' if name.empty?
    name.gsub(/[\/\\:\0]/, '-').gsub(/['"]/, '').gsub(/\s+/, ' ').strip
  end

  def self.tagged_year(track)
    year = Integer(track['year'])
    year if year.between?(1000, 9999)
  rescue ArgumentError, TypeError
    nil
  end

  def self.tagged_track(track)
    number = Integer(track['track'])
    number if number > 0
  rescue ArgumentError, TypeError
    nil
  end

  def self.mkdir_remote(dir)
    run!(*ssh_command, "mkdir -p -- #{Shellwords.escape(dir)}")
  end

  def self.rsync_file(local, remote_file)
    host = ENV.fetch('JELLYFIN_SSH', 'ubuntu@jellyfin')
    run!(
      'rsync', '-avz',
      '-e', ssh_rsh,
      local,
      "#{host}:#{Shellwords.escape(remote_file)}"
    )
  end

  def self.refresh_library
    url = URI.parse(ENV.fetch('JELLYFIN_URL') + '/Library/Refresh')
    http = Net::HTTP.new(url.host, url.port)
    http.use_ssl = url.scheme == 'https'
    http.open_timeout = 5
    http.read_timeout = 10
    request = Net::HTTP::Post.new(url)
    request['Authorization'] = authorization_header
    response = http.request(request)
    unless response.is_a?(Net::HTTPSuccess) || response.code == '204'
      warn "jellyfin refresh HTTP #{response.code}"
    end
  rescue StandardError => error
    warn "jellyfin refresh skipped: #{error.message}"
  end

  def self.authorization_header
    token = ENV.fetch('JELLYFIN_API_KEY')
    %(MediaBrowser Client="ytq", Device="ytq", DeviceId="ytq", Version="1.0.0", Token="#{token}")
  end

  def self.ssh_command
    [
      'ssh',
      '-i', ssh_key,
      '-o', 'BatchMode=yes',
      '-o', 'IdentitiesOnly=yes',
      ENV.fetch('JELLYFIN_SSH', 'ubuntu@jellyfin')
    ]
  end

  def self.ssh_rsh
    "ssh -i #{Shellwords.escape(ssh_key)} -o BatchMode=yes -o IdentitiesOnly=yes"
  end

  def self.ssh_key
    File.expand_path(ENV.fetch('JELLYFIN_SSH_KEY', '~/.ssh/ec2'))
  end

  def self.run!(*cmd)
    stdout, stderr, status = Open3.capture3(*cmd)
    unless status.success?
      raise "#{cmd.first} failed: #{stderr.to_s.strip}"
    end
    stdout
  end

  def self.stringify_keys(track)
    return {} unless track
    track.each_with_object({}) { |(key, value), memo| memo[key.to_s] = value }
  end
end
