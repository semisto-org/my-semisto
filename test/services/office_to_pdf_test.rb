require "test_helper"

class OfficeToPdfTest < ActiveSupport::TestCase
  # A stand-in `soffice`, first in the PATH.
  def with_soffice(script)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "soffice")
      File.write(path, "#!/bin/sh\n#{script}\n")
      File.chmod(0o755, path)
      before = ENV["PATH"]
      ENV["PATH"] = "#{dir}:#{before}"
      yield dir
    ensure
      ENV["PATH"] = before
    end
  end

  setup { @docx = file_fixture("notes-brutes.docx").to_s }

  test "converts a real Word file" do
    skip "LibreOffice is not installed here" unless OfficeToPdf.available?

    text = HexaPDF::Document.new(io: StringIO.new(OfficeToPdf.convert(@docx)))
    assert_operator text.pages.count, :>=, 1
  end

  test "gives LibreOffice none of the app's environment" do
    ENV["OFFICE_TEST_SECRET"] = "s3cret"
    with_soffice('printf "%%PDF-%s" "$OFFICE_TEST_SECRET" > "$HOME/source.pdf"') do
      assert_equal "%PDF-", OfficeToPdf.convert(@docx)
    end
  ensure
    ENV.delete("OFFICE_TEST_SECRET")
  end

  test "says so when nothing comes out, or not a PDF" do
    with_soffice("echo 'source file could not be loaded'") do
      assert_match(/could not be loaded/, assert_raises(OfficeToPdf::Failure) { OfficeToPdf.convert(@docx) }.message)
    end
    with_soffice('echo hello > "$HOME/source.pdf"') { assert_raises(OfficeToPdf::Failure) { OfficeToPdf.convert(@docx) } }
  end

  test "stops LibreOffice and its child past the deadline" do
    with_soffice('sleep 60 & echo $! > "$(dirname "$0")/child"; wait') do |dir|
      assert_raises(OfficeToPdf::Failure) { OfficeToPdf.convert(@docx, timeout: 1) }
      child = File.read(File.join(dir, "child")).to_i
      sleep 0.2
      state = File.exist?("/proc/#{child}/stat") ? File.read("/proc/#{child}/stat").split[2] : "gone"
      assert_includes %w[gone Z], state
    end if File.directory?("/proc")
  end
end
