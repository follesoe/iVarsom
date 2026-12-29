require "deliver"

module ReleaseAssets
  LIMITS = {
    "name" => 30, "subtitle" => 30, "keywords" => 100,
    "promotional_text" => 170, "description" => 4000, "release_notes" => 4000
  }.freeze

  # Local checks only: this does not authenticate or modify App Store Connect.
  def self.validate!(platform:, metadata:, screenshots:)
    locales = Dir.children(metadata).select { |name| File.directory?(File.join(metadata, name)) && name != "review_information" }.sort
    raise "No metadata locales in #{metadata}" if locales.empty?
    screenshot_locales = Dir.children(screenshots).select { |name| File.directory?(File.join(screenshots, name)) }.sort
    raise "Metadata and screenshot locales differ for #{platform}" unless locales == screenshot_locales

    locales.each do |locale|
      raise "Unsupported App Store locale: #{locale}" unless Deliver::Languages::ALL_LANGUAGES.include?(locale)
      LIMITS.each do |field, limit|
        path = File.join(metadata, locale, "#{field}.txt")
        value = File.read(path, encoding: "UTF-8").strip
        raise "Empty metadata: #{path}" if value.empty?
        raise "#{path}: #{value.length} characters exceeds #{limit}" if value.length > limit
      end

      paths = Dir.glob(File.join(screenshots, locale, "*.{png,jpg,jpeg}"))
      raise "No screenshots for #{platform}/#{locale}" if paths.empty?
      counts = Hash.new(0)
      paths.each do |path|
        type = Deliver::AppScreenshot.calculate_display_type(path)
        raise "Unsupported screenshot size: #{path}" unless type
        raise "Wrong platform screenshot: #{path} (#{type})" unless (platform == "osx") == (type == "APP_DESKTOP")
        if File.extname(path) == ".png"
          header = File.binread(path, 26)
          raise "PNG must be RGB without alpha: #{path}" unless header.start_with?("\x89PNG\r\n\x1a\n".b) && header.getbyte(25) == 2
        end
        counts[type] += 1
      end
      counts.sort.each do |type, count|
        raise "#{platform}/#{locale}/#{type}: #{count} screenshots exceeds 10" if count > 10
        puts "#{platform}/#{locale}/#{type}: #{count} screenshots"
      end
    end
  end
end
