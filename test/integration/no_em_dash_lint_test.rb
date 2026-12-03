require "test_helper"
require "ripper"

# The repository rule: never an em dash in what people read. The React side has
# a strict scan (frontend/src/test/noEmDash.test.ts, zero allowed). Rails still
# carries several hundred, in French locale values, in views (text and ERB
# comments alike) and in the string literals of the Ruby and Stimulus code (a
# read model or a helper carries its strings straight into a v2 screen), too
# many to rewrite in one go without reading each sentence. In code, only what
# can reach a person counts: a Ruby string literal (Ripper, so a comment is
# never one) and a JavaScript string or template outside comments. Logs, LLM
# prompts and the OpenAPI descriptions are still in the baseline.
#
# So this is a RATCHET, file by file, against `test/lint/em_dash_baseline.yml`:
#   • a file that gains one fails, and the message names the file and its lines;
#   • a file that loses some (or all) fails too, asking to lower its line in the
#     baseline, so the count can only go down and never quietly back up;
#   • a NEW file starts at zero.
# To refresh after a cleanup: `EM_DASH_BASELINE=write bin/rails test test/integration/no_em_dash_lint_test.rb`.
class NoEmDashLintTest < ActiveSupport::TestCase
  EM_DASH = [ 0x2014 ].pack("U")
  FORMS = [ EM_DASH, "&mdash;", "&#8212;", "&#x2014;" ].freeze
  BASELINE = Rails.root.join("test/lint/em_dash_baseline.yml")

  # Locale VALUES only (a comment in a YAML file is not shown); every line of a view.
  def self.counts
    locales = (Dir[Rails.root.join("config/locales/**/*.fr.yml")] + [ Rails.root.join("config/locales/fr.yml").to_s ]).uniq.sort.to_h do |path|
      [ relative(path), strings(YAML.load_file(path, aliases: true)).count { |s| s.include?(EM_DASH) } ]
    end
    views = Dir[Rails.root.join("app/views/**/*")].select { File.file?(_1) }.sort.to_h do |path|
      [ relative(path), lines_with_dash(path).size ]
    end
    code = (Dir[Rails.root.join("app/**/*.rb")] + Dir[Rails.root.join("app/javascript/**/*.js")]).sort.to_h do |path|
      [ relative(path), lines_with_dash(path).size ]
    end
    locales.merge(views).merge(code).reject { |_, n| n.zero? }
  end

  def self.strings(value)
    case value
    when Hash then value.values.flat_map { strings(_1) }
    when Array then value.flat_map { strings(_1) }
    when String then [ value ]
    else []
    end
  end

  def self.lines_with_dash(path)
    path = path.to_s
    return ruby_string_lines(path) if path.end_with?(".rb")
    return js_string_lines(path) if path.end_with?(".js")

    File.readlines(path, encoding: "UTF-8").each_with_index.filter_map do |line, i|
      i + 1 if dash?(line)
    end
  end

  def self.dash?(text) = FORMS.any? { text.downcase.include?(_1) }

  # A Ruby token holds its escapes as written: "\u2014" is an em dash once the
  # string is built, and it counts like the character itself.
  RUBY_ESCAPES = [ "\\u2014", "\\u{2014}" ].freeze

  # Lines of a Ruby file where a string literal holds an em dash. A token can
  # span lines (a heredoc), so each of its lines is looked at on its own.
  def self.ruby_string_lines(path)
    Ripper.lex(File.read(path, encoding: "UTF-8")).flat_map do |(row, _), type, token|
      next [] unless type == :on_tstring_content
      token.lines.each_with_index.filter_map do |line, i|
        row + i if dash?(line) || RUBY_ESCAPES.any? { line.downcase.include?(_1) }
      end
    end.uniq.sort
  end

  # After one of these (or at the start), a "/" opens a regex literal, not a division.
  JS_REGEX_AFTER = "(,=:[!&|?{};+-*%<>~^".chars.freeze
  JS_REGEX_KEYWORDS = %w[return typeof case do else in of new delete void throw yield await].freeze

  # Lines of a JavaScript file where an em dash sits in code or in a string,
  # outside comments and regex literals (a pattern that matches a dash shows
  # nothing to anyone). A small scanner, not a parser: it knows strings,
  # templates, regex literals and both comment forms, which is all a
  # Stimulus controller needs.
  def self.js_string_lines(path)
    source = File.read(path, encoding: "UTF-8")
    found = []
    line = 1
    state = nil
    in_class = false
    previous = nil # last significant character outside comments
    word = +""     # identifier that ends right before the current position
    i = 0
    while i < source.size
      char = source[i]
      after = source[i + 1]
      case state
      when nil
        if char == "/" && after == "/" then state = :line; i += 1
        elsif char == "/" && after == "*" then state = :block; i += 1
        elsif char == "/" && (previous.nil? || JS_REGEX_AFTER.include?(previous) || JS_REGEX_KEYWORDS.include?(word))
          state = :regex
          in_class = false
        elsif [ "'", '"', "`" ].include?(char) then state = char
        end
      when :line then state = nil if char == "\n"
      when :block then (state = nil; i += 1) if char == "*" && after == "/"
      when :regex
        if char == "\\" then i += 1
        elsif char == "[" then in_class = true
        elsif char == "]" then in_class = false
        elsif (char == "/" && !in_class) || char == "\n" then state = :closed
        end
      else
        if char == "\\" then (line += 1 if after == "\n"); i += 1
        elsif char == state || (char == "\n" && state != "`") then state = :closed
        end
      end
      found << line if char == EM_DASH && [ nil, "'", '"', "`" ].include?(state)
      if state == :closed
        state = nil
        previous = ")" # a closed literal is a value: a "/" after it divides
        word = +""
      elsif state.nil? && char !~ /\s/
        word = char.match?(/[\w$]/) ? (previous.to_s.match?(/[\w$]/) ? word + char : char.dup) : +""
        previous = char
      end
      line += 1 if char == "\n"
      i += 1
    end
    found.uniq
  end

  def self.relative(path) = Pathname(path).relative_path_from(Rails.root).to_s

  test "no file gains an em dash; a file that loses some lowers its baseline" do
    counts = self.class.counts
    if ENV["EM_DASH_BASELINE"] == "write"
      File.write(BASELINE, "# #{counts.values.sum} em dashes left, file by file (no_em_dash_lint_test.rb).\n#{counts.to_yaml.delete_prefix("---\n")}")
      skip "baseline written"
    end

    baseline = YAML.load_file(BASELINE)
    grown = counts.select { |file, n| n > baseline.fetch(file, 0) }.map do |file, n|
      where = file.end_with?(".yml") ? "" : " (lines #{self.class.lines_with_dash(Rails.root.join(file)).join(", ")})"
      "#{file}: #{n} em dashes, #{baseline.fetch(file, 0)} allowed#{where}"
    end
    assert_empty grown, "An em dash came in. Use a colon or a comma instead:\n#{grown.join("\n")}"

    shrunk = baseline.select { |file, n| counts.fetch(file, 0) < n }.map { |file, n| "#{file}: #{n} → #{counts.fetch(file, 0)}" }
    assert_empty shrunk, "Fewer em dashes than the baseline says: lower these lines in #{self.class.relative(BASELINE)} " \
                         "(or rerun with EM_DASH_BASELINE=write):\n#{shrunk.join("\n")}"
  end

  # The scanners themselves, on small sources. EM_DASH is interpolated so this
  # file never holds the character outside the constant.
  def scan(extension, source)
    Tempfile.create([ "scan", extension ]) do |file|
      file.write(source)
      file.flush
      self.class.lines_with_dash(file.path)
    end
  end

  test "Ruby: a literal counts, its escape too, a comment never" do
    source = <<~RUBY
      # a comment #{EM_DASH} never counts
      a = "x #{EM_DASH} y"
      b = "x \\u2014 y"
      c = "x \\u{2014} y"
      d = /[\\u2014-]/
      e = "x - y"
    RUBY
    assert_equal [ 2, 3, 4, 5 ], scan(".rb", source)
  end

  test "JavaScript: strings and templates count, comments and regex literals do not" do
    source = <<~JS
      // a comment #{EM_DASH}
      const a = "x #{EM_DASH} y"
      const b = `x ${a} #{EM_DASH}`
      const c = text.replace(/[#{EM_DASH}-]/g, "")
      const d = total / count, e = "#{EM_DASH}"
      /* a block #{EM_DASH} */ const f = 1
      if (ok) return /#{EM_DASH}/.test(a)
    JS
    assert_equal [ 2, 3, 5 ], scan(".js", source)
  end
end
