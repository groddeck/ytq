class AppEnv
  def self.load!(path = default_path)
    return unless File.exist?(path)
    File.readlines(path, encoding: 'UTF-8').each do |line|
      line = line.strip
      next if line.empty? || line.start_with?('#')
      key, value = line.split('=', 2)
      next unless key && value
      ENV[key] ||= value
    end
  end

  def self.default_path
    File.expand_path('../.env', __dir__)
  end
end
