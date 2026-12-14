require 'fileutils'
require 'json'
require 'open3'

class YoutubeExtract
  YOUTUBE_ID = /\A[A-Za-z0-9_-]{11}\z/

  def self.media_dir
    File.expand_path(ENV['MEDIA_DIR'] || File.join(__dir__, '..', 'media'))
  end

  def self.download(youtube_id)
    id = youtube_id.to_s
    unless id.match?(YOUTUBE_ID)
      raise ArgumentError, 'invalid youtube id'
    end

    FileUtils.mkdir_p(media_dir)
    stdout, stderr, status = Open3.capture3(*yt_dlp_command(id))

    unless status.success?
      raise "yt-dlp extract failed: #{stderr.to_s.strip}"
    end

    parse_info_file(id).merge(
      'youtube_id' => id,
      'path' => File.join(media_dir, "#{id}.mp3")
    )
  end

  def self.yt_dlp_command(id)
    [
      'yt-dlp',
      '-x',
      '--audio-format', 'mp3',
      '--no-warnings',
      '--embed-metadata',
      '--embed-thumbnail',
      '--convert-thumbnails', 'jpg',
      '--no-embed-info-json',
      '--no-embed-chapters',
      '--write-info-json',
      '--parse-metadata', '%(track,title)s:%(meta_title)s',
      '--parse-metadata', '%(artist,channel,uploader)s:%(meta_artist)s',
      '--parse-metadata', '%(album)s:%(meta_album)s',
      '--download-archive', File.join(media_dir, 'ytdl.arch'),
      '-o', File.join(media_dir, '%(id)s.%(ext)s'),
      '--',
      "https://www.youtube.com/watch?v=#{id}"
    ]
  end

  def self.parse_info_file(id)
    path = File.join(media_dir, "#{id}.info.json")
    return fallback_info(id) unless File.exist?(path)
    parse_info(JSON.parse(File.read(path, encoding: 'UTF-8')))
  end

  def self.parse_info(item)
    thumbs = Array(item['thumbnails'])
    thumbnail = item['thumbnail'] || (thumbs.last && thumbs.last['url'])
    title = first_present(item['track'], item['fulltitle'], item['title'])
    artist = first_present(item['artist'], item['artists'], item['creator'], item['channel'], item['uploader'])
    {
      'youtube_id' => item['id'],
      'title' => title,
      'artist' => artist,
      'album' => first_present(item['album']),
      'duration' => item['duration'],
      'duration_string' => item['duration_string'],
      'thumbnail' => thumbnail,
      'url' => item['webpage_url'] || item['url'],
      'channel' => first_present(item['channel'], item['uploader']),
      'description' => item['description']
    }
  end

  def self.fallback_info(id)
    {
      'youtube_id' => id,
      'title' => id,
      'artist' => nil,
      'album' => nil,
      'duration' => nil,
      'duration_string' => nil,
      'thumbnail' => "https://i.ytimg.com/vi/#{id}/hqdefault.jpg",
      'url' => "https://www.youtube.com/watch?v=#{id}",
      'channel' => nil,
      'description' => nil
    }
  end

  def self.first_present(*values)
    values.flatten.compact.map { |value| value.to_s.strip }.reject(&:empty?).first
  end
end
