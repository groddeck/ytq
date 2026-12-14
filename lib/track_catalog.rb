require 'fileutils'
require 'sqlite3'
require 'time'

class TrackCatalog
  COLUMNS = %w[
    youtube_id title artist album duration duration_string
    thumbnail path url channel description extracted_at jellyfin_path
  ].freeze

  def self.path
    File.expand_path(ENV['CATALOG_PATH'] || File.join(__dir__, '..', 'db', 'tracks.sqlite3'))
  end

  def self.db
    if @db && @opened_path != path
      @db.close
      @db = nil
    end
    @db ||= begin
      FileUtils.mkdir_p(File.dirname(path))
      database = SQLite3::Database.new(path)
      database.results_as_hash = true
      migrate(database)
      @opened_path = path
      database
    end
  end

  def self.reset!
    @db.close if @db
    @db = nil
    @opened_path = nil
  end

  def self.migrate(database)
    database.execute <<~SQL
      CREATE TABLE IF NOT EXISTS tracks (
        youtube_id TEXT PRIMARY KEY,
        title TEXT,
        artist TEXT,
        album TEXT,
        duration INTEGER,
        duration_string TEXT,
        thumbnail TEXT,
        path TEXT,
        url TEXT,
        channel TEXT,
        description TEXT,
        extracted_at TEXT NOT NULL,
        jellyfin_path TEXT
      )
    SQL
    columns = database.execute('PRAGMA table_info(tracks)').map { |row| row['name'] || row[1] }
    unless columns.include?('jellyfin_path')
      database.execute('ALTER TABLE tracks ADD COLUMN jellyfin_path TEXT')
    end
  end

  def self.upsert(attrs)
    attrs = stringify_keys(attrs)
    id = attrs['youtube_id'] || attrs['id']
    raise ArgumentError, 'missing youtube id' if id.to_s.empty?

    row = {
      'youtube_id' => id,
      'title' => attrs['title'] || attrs['fulltitle'],
      'artist' => attrs['artist'],
      'album' => attrs['album'],
      'duration' => attrs['duration'],
      'duration_string' => attrs['duration_string'],
      'thumbnail' => attrs['thumbnail'],
      'path' => attrs['path'],
      'url' => attrs['url'] || "https://www.youtube.com/watch?v=#{id}",
      'channel' => attrs['channel'],
      'description' => attrs['description'],
      'extracted_at' => Time.now.utc.iso8601,
      'jellyfin_path' => attrs['jellyfin_path']
    }

    placeholders = COLUMNS.map { '?' }.join(', ')
    updates = (COLUMNS - ['youtube_id']).map { |column| "#{column}=excluded.#{column}" }.join(', ')
    db.execute(
      "INSERT INTO tracks (#{COLUMNS.join(', ')}) VALUES (#{placeholders}) ON CONFLICT(youtube_id) DO UPDATE SET #{updates}",
      COLUMNS.map { |column| row[column] }
    )
    find(id)
  end

  def self.find(youtube_id)
    row_to_track(db.get_first_row('SELECT * FROM tracks WHERE youtube_id = ?', youtube_id))
  end

  def self.all
    db.execute('SELECT * FROM tracks ORDER BY extracted_at DESC').map { |row| row_to_track(row) }
  end

  def self.row_to_track(row)
    return nil unless row
    COLUMNS.each_with_object({}) { |column, memo| memo[column] = row[column] }
  end

  def self.stringify_keys(attrs)
    return {} unless attrs
    attrs.each_with_object({}) do |(key, value), memo|
      memo[key.to_s] = value
    end
  end
end
