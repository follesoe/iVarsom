require "deliver"
require "digest/md5"
require "fastlane_core/video_utils"
require "json"
require "open3"

module ReleaseAssets
  LIMITS = {
    "name" => 30, "subtitle" => 30, "keywords" => 100,
    "promotional_text" => 170, "description" => 4000, "release_notes" => 4000
  }.freeze
  PREVIEW_SECONDS = (15.0..30.0).freeze
  PREVIEW_BYTES = 500 * 1024 * 1024
  PREVIEWS_PER_DEVICE = 3
  PREVIEW_WAIT_MINUTES = 30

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

  # Deliver skips an app preview it can't use with only a log line, so stop here instead.
  # The file name needs Apple's device type, for example 01_iphone_67_preview.mp4.
  def self.validate_previews!(metadata:, previews:)
    unless Dir.exist?(previews)
      puts "ios: no app previews"
      return
    end

    locales = Dir.children(metadata).select { |name| File.directory?(File.join(metadata, name)) && name != "review_information" }.sort
    raise "Metadata and app preview locales differ" unless locales == preview_locales(previews)

    locales.each do |locale|
      paths = preview_paths(previews, locale)
      raise "No app previews for ios/#{locale}" if paths.empty?
      paths.each { |path| validate_preview!(path) }
      paths.group_by { |path| preview_type(path) }.sort.each do |type, files|
        raise "ios/#{locale}/#{type}: #{files.size} app previews exceeds #{PREVIEWS_PER_DEVICE}" if files.size > PREVIEWS_PER_DEVICE
        puts "ios/#{locale}/#{type}: #{files.size} app previews"
      end
    end
  end

  # Finds an open draft with this version. Unlike deliver's app_version, it never creates or renames one.
  def self.draft!(platform:, version:)
    config = CredentialsManager::AppfileConfig
    Spaceship::ConnectAPI.login(config.try_fetch_value(:apple_id), nil, use_portal: false, use_tunes: true)
    app = Spaceship::ConnectAPI::App.find(config.try_fetch_value(:app_identifier))
    draft = app.get_edit_app_store_version(platform: Spaceship::ConnectAPI::Platform.map(platform))
    raise "No open #{platform} draft for version #{version}" unless draft&.version_string == version
    raise "The #{platform} draft is waiting for review" if draft.app_store_state == "WAITING_FOR_REVIEW"
    draft
  end

  # True when the draft has exactly the local app previews, compared by checksum.
  def self.previews_match?(draft:, previews:)
    remote = localizations(draft)
    preview_locales(previews).all? do |locale|
      remote[locale] && local_checksums(previews, locale) == remote_checksums(remote[locale].get_app_preview_sets)
    end
  end

  # Replaces the sets that differ from the local files. This does not use deliver: fastlane 2.241.1
  # sets the poster before Apple has processed the movie, which always fails. Apple's default
  # poster is the picture at 5 seconds, the one these movies are made for.
  def self.upload_previews!(draft:, previews:)
    remote = localizations(draft)
    missing = preview_locales(previews) - remote.keys
    raise "The draft has no #{missing.join(", ")}" unless missing.empty?

    uploads = FastlaneCore::QueueWorker.new do |set, locale, paths|
      # One at a time within a set, since that is the order in the store.
      paths.each do |path|
        set.upload_preview(path: path, wait_for_processing: false)
        puts "Uploaded ios/#{locale}/#{File.basename(path)}"
      end
    end
    preview_locales(previews).each do |locale|
      expected = local_checksums(previews, locale)
      sets = remote[locale].get_app_preview_sets
      uploaded = remote_checksums(sets)
      sets.reject { |set| expected[set.preview_type] == uploaded[set.preview_type] }
        .each { |set| (set.app_previews || []).each(&:delete!) }

      preview_paths(previews, locale).group_by { |path| preview_type(path) }.each do |type, paths|
        next if expected[type] == uploaded[type]
        set = sets.find { |candidate| candidate.preview_type == type }
        set ||= remote[locale].create_app_preview_set(attributes: { previewType: type })
        uploads.enqueue([set, locale, paths])
      end
    end
    uploads.start
  end

  # Returns when Apple has processed every movie, and stops if one is rejected or it takes too long.
  def self.wait_for_previews!(draft:, minutes: PREVIEW_WAIT_MINUTES, interval: 30)
    deadline = Time.now + minutes * 60
    loop do
      states = localizations(draft).flat_map do |locale, localization|
        localization.get_app_preview_sets.flat_map do |set|
          (set.app_previews || []).map { |preview| ["ios/#{locale}/#{set.preview_type}", *preview_state(preview)] }
        end
      end
      rejected = states.select { |_, state, _| state == "FAILED" }
      raise "Apple rejected #{rejected.map { |name, _, errors| "#{name} #{errors}" }.join(", ")}" unless rejected.empty?

      waiting = states.reject { |_, state, _| state == "COMPLETE" }
      return puts("Apple has processed all #{states.size} app previews") if waiting.empty?
      if Time.now >= deadline
        raise "Apple is still processing #{waiting.map(&:first).join(", ")}. Run this again later: it won't upload them twice"
      end
      puts "Apple is processing #{waiting.size} of #{states.size} app previews"
      sleep(interval)
    end
  end

  # Spaceship's model lacks videoDeliveryState. assetDeliveryState only says that the file has arrived.
  def self.preview_state(preview)
    attributes = Spaceship::ConnectAPI.get_app_preview(app_preview_id: preview.id).body.dig("data", "attributes")
    states = attributes.values_at("assetDeliveryState", "videoDeliveryState").compact
    failed = states.find { |state| state["state"] == "FAILED" }
    return ["FAILED", failed["errors"]] if failed
    [attributes.dig("videoDeliveryState", "state"), []]
  end

  def self.localizations(draft)
    draft.get_app_store_version_localizations.to_h { |localization| [localization.locale, localization] }
  end

  def self.preview_locales(previews)
    Dir.children(previews).select { |name| File.directory?(File.join(previews, name)) }.sort
  end

  def self.local_checksums(previews, locale)
    preview_paths(previews, locale).group_by { |path| preview_type(path) }
      .transform_values { |paths| paths.map { |path| Digest::MD5.file(path).hexdigest }.sort }
  end

  def self.remote_checksums(sets)
    sets.reject { |set| (set.app_previews || []).empty? }
      .to_h { |set| [set.preview_type, set.app_previews.map { |preview| preview.source_file_checksum.to_s }.sort] }
  end

  def self.preview_paths(previews, locale)
    Dir.glob(File.join(previews, locale, "*")).select { |path| File.file?(path) }.sort
  end

  def self.preview_type(path)
    Spaceship::ConnectAPI::AppPreviewSet.preview_type_from_filename(File.basename(path))
  end

  def self.validate_preview!(path)
    raise "Not an mp4, mov or m4v file: #{path}" unless %w[.mp4 .mov .m4v].include?(File.extname(path).downcase)
    type = preview_type(path)
    raise "No device type in the file name: #{path}" unless type
    raise "App preview exceeds 500 MB: #{path}" if File.size(path) > PREVIEW_BYTES

    seconds = FastlaneCore::VideoUtils.read_video_duration_seconds(path)
    raise "App preview must be 15 to 30 seconds: #{path} (#{seconds&.round(2)})" unless seconds && PREVIEW_SECONDS.cover?(seconds)
    size = FastlaneCore::VideoUtils.read_video_resolution(path)
    unless size && Spaceship::ConnectAPI::AppPreviewSet.validate_video_resolution(*size, type)
      raise "Wrong app preview size for #{type}: #{path} (#{size&.join("x")})"
    end
    validate_preview_streams!(path)
  end

  # Codec, frame rate and sound are only in the streams, which deliver does not check.
  def self.validate_preview_streams!(path)
    output, status = Open3.capture2("ffprobe", "-v", "error", "-show_streams", "-of", "json", path)
    raise "Unreadable app preview: #{path}" unless status.success?
    streams = JSON.parse(output).fetch("streams")
    video = streams.find { |stream| stream["codec_type"] == "video" }
    audio = streams.find { |stream| stream["codec_type"] == "audio" }
    raise "App preview must be H.264 or ProRes: #{path}" unless video && %w[h264 prores].include?(video["codec_name"])
    raise "App preview exceeds 30 frames per second: #{path}" if video["r_frame_rate"].to_r > 30
    raise "App preview needs a stereo sound track, which can be silent: #{path}" unless audio && audio["channels"] == 2
  rescue Errno::ENOENT
    raise "ffprobe is needed to check app previews: brew install ffmpeg"
  end

  private_class_method :preview_state, :localizations, :preview_locales, :local_checksums, :remote_checksums,
                       :preview_paths, :preview_type, :validate_preview!, :validate_preview_streams!
end
