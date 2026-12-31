require "vips"
require "open3"

# A logo as we keep it: a PNG of 640 px at most, its empty margins cut off, so
# that two logos side by side have the same presence on screen.
#
# A white logo drawn for a dark background would be invisible on our cards: it
# gets a dark one (`light?` tells the finder, which prefers another version).
class OrganisationLogo::Picture
  SIZE = 640
  MIN_WIDTH = 24
  MIN_HEIGHT = 16
  MAX_RATIO = 12
  MAX_PIXELS = 60_000_000
  DARK = [ 43, 40, 64 ].freeze
  LIGHT = 205

  attr_reader :width, :height

  def initialize(bytes)
    bytes = bytes.to_s.b
    bytes = Ico.largest_png(bytes) || raise(OrganisationLogo::Unreadable, "ico") if Ico.ico?(bytes)
    bytes = rasterise(bytes) if svg?(bytes)
    image = Vips::Image.new_from_buffer(bytes, "")
    raise OrganisationLogo::Unreadable, "too large" if image.width * image.height > MAX_PIXELS

    @image = trim(normalized(image)).copy_memory
    @width = @image.width
    @height = @image.height
    raise OrganisationLogo::Unreadable, "too small" if @width < MIN_WIDTH || @height < MIN_HEIGHT
    raise OrganisationLogo::Unreadable, "not a logo shape" if @width > @height * MAX_RATIO || @height > @width * 4
  rescue Vips::Error => e
    raise OrganisationLogo::Unreadable, e.message.lines.first.to_s.strip
  end

  # Drawn for a dark background: see-through, and what is drawn is nearly white.
  def light?
    return @light if defined?(@light)

    alpha = @image[3]
    cover = alpha.avg / 255.0
    @light = cover.between?(0.001, 0.97) && ((luminance * alpha / 255.0).avg / cover) > LIGHT
  end

  def to_png
    image = light? ? on_dark(@image) : @image
    image.write_to_buffer(".png", strip: true)
  end

  private

  def normalized(image)
    image = image.autorot
    image = image.thumbnail_image(SIZE, height: SIZE, size: :down)
    image = image.colourspace(:srgb) unless image.interpretation == :srgb
    image = image.cast(:uchar)
    image.has_alpha? ? image : image.bandjoin(255)
  end

  def luminance = @image[0] * 0.299 + @image[1] * 0.587 + @image[2] * 0.114

  # The margins: what is see-through, or the same colour as the top left corner.
  def trim(image)
    solid = image[3].min > 250
    left, top, width, height =
      if solid
        flat = image.extract_band(0, n: 3)
        flat.find_trim(threshold: 12, background: flat.getpoint(0, 0))
      else
        image[3].find_trim(threshold: 12, background: [ 0 ])
      end
    raise OrganisationLogo::Unreadable, "empty" if width < 2 || height < 2

    # A coloured square keeps its margins: they are part of the drawing.
    return image if solid && image.getpoint(0, 0).first(3).min < 235

    image.crop(left, top, width, height)
  end

  def on_dark(image)
    margin = (image.height * 0.25).round.clamp(8, 80)
    image.embed(margin, margin, image.width + margin * 2, image.height + margin * 2, extend: :background, background: [ 0, 0, 0, 0 ])
         .flatten(background: DARK)
  end

  def svg?(bytes) = bytes.byteslice(0, 4096).to_s.match?(/<svg[\s>]/i) || bytes.start_with?("<?xml".b)

  # Active Storage closes the readers libvips does not vouch for, SVG among
  # them, for the whole process: this one is drawn in a process of its own, with
  # little time to do it.
  DRAW = <<~RUBY.freeze
    require "vips"
    data = $stdin.binmode.read
    page = Vips::Image.svgload_buffer(data)
    scale = (#{SIZE}.0 / [ page.width, page.height, 1 ].max).clamp(0.01, 40)
    $stdout.binmode.write(Vips::Image.svgload_buffer(data, scale: scale).write_to_buffer(".png"))
  RUBY

  def rasterise(bytes)
    env = { "VIPS_BLOCK_UNTRUSTED" => nil, "BUNDLE_GEMFILE" => Rails.root.join("Gemfile").to_s }
    out, _err, status = Open3.capture3(env, RbConfig.ruby, "-rbundler/setup", "-e", DRAW, stdin_data: bytes, binmode: true, rlimit_cpu: [ 10, 10 ])
    raise OrganisationLogo::Unreadable, "svg" unless status.success? && out.present?

    out
  end

  # favicon.ico: only the PNG it may carry, libvips does not read the rest.
  module Ico
    PNG = "\x89PNG".b.freeze

    def self.ico?(bytes) = bytes.start_with?("\x00\x00\x01\x00".b)

    def self.largest_png(bytes)
      count = bytes.unpack1("@4v").to_i.clamp(0, 40)
      pictures = Array.new(count) do |i|
        size, offset = bytes.unpack("@#{6 + i * 16 + 8}VV")
        bytes.byteslice(offset, size) if size && offset
      end
      pictures.compact.select { |b| b.start_with?(PNG) }.max_by(&:bytesize)
    rescue ArgumentError
      nil
    end
  end
end
