require 'json'
require 'open3'

class YoutubeSearch
  DEFAULT_LIMIT = 10

  def self.search(term, limit: DEFAULT_LIMIT)
    limit = Integer(limit)
    limit = DEFAULT_LIMIT if limit <= 0

    stdout, stderr, status = Open3.capture3(
      'yt-dlp',
      "ytsearch#{limit}:#{term}",
      '--dump-json',
      '--flat-playlist',
      '--skip-download',
      '--no-warnings'
    )

    unless status.success?
      raise "yt-dlp search failed: #{stderr.to_s.strip}"
    end

    stdout.each_line.filter_map do |line|
      line = line.strip
      next if line.empty?
      parse_entry(JSON.parse(line))
    end
  end

  def self.parse_entry(item)
    thumbs = Array(item['thumbnails'])
    thumbnail = item['thumbnail'] ||
      (thumbs.last && thumbs.last['url']) ||
      default_thumbnail(item['id'])

    title = item['fulltitle'] || item['title']
    url = item['webpage_url'] || item['url']
    url ||= "https://www.youtube.com/watch?v=#{item['id']}" if item['id']

    {
      id: item['id'],
      fulltitle: title,
      title: item['title'] || title,
      thumbnail: thumbnail,
      duration: item['duration'],
      duration_string: item['duration_string'],
      channel: item['channel'] || item['uploader'],
      uploader: item['uploader'] || item['channel'],
      description: item['description'],
      view_count: item['view_count'],
      url: url
    }
  end

  def self.default_thumbnail(id)
    return nil unless id
    "https://i.ytimg.com/vi/#{id}/hqdefault.jpg"
  end
end
