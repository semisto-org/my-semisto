require "test_helper"

# « Convertir en PDF » a Word file of the Bibliothèque: the PDF takes its place, the .docx stays in the versions.
class ApiLibraryPdfConversionTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    token = ApiToken.create!(user: @user, hub: @hub, name: "pdf", scopes: %w[projecto])
    @headers = { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s, "Accept" => "application/json" }
    @root = BibliothequeDuHub.new(@user, @hub).library.root_recording
    @file = add_file("Contrat.docx", Upload::WORD_TYPE)
  end

  def add_file(name, type)
    Recording.compose!(bucket: @root.bucket, creator: @user, parent: @root, recordable: Upload.new, title: name).tap do |r|
      r.recordable.file.attach(io: StringIO.new("word"), filename: name, content_type: type, identify: false)
      r.recordable.save!
    end
  end

  def with_converter(result)
    original = OfficeToPdf.method(:convert)
    OfficeToPdf.define_singleton_method(:convert) { |_path, **| result.respond_to?(:call) ? result.call : result }
    yield
  ensure
    OfficeToPdf.define_singleton_method(:convert, original)
  end

  def convert(file = @file) = post("/api/v1/my/library/uploads/#{file.id}/convert_to_pdf", headers: @headers, as: :json)

  def read(file = @file)
    get "/api/v1/my/library/uploads/#{file.id}", headers: @headers
    response.parsed_body["upload"]
  end

  test "the PDF replaces the Word file, which stays downloadable in the versions" do
    assert_equal({ "available" => true, "state" => nil }, read["pdf_conversion"])
    assert_enqueued_jobs(1, only: UploadPdfConversionJob) { 2.times { convert } }
    assert_response :accepted
    assert_equal "pending", response.parsed_body.dig("upload", "pdf_conversion", "state")

    with_converter("%PDF-1.7 x") { perform_enqueued_jobs(only: UploadPdfConversionJob) }
    upload = read
    assert_equal "Contrat.pdf", upload["title"]
    assert_equal [ "Contrat.pdf", "application/pdf" ], upload["file"].values_at("filename", "content_type")
    assert_equal({ "available" => false, "state" => nil }, upload["pdf_conversion"])
    version = upload["versions"].sole
    assert_equal [ "Contrat.docx", @user.display_name ], version.values_at("filename", "author")
    assert_match(/Contrat\.docx/, version["download_url"])
    assert_equal "word", @file.recordable.reload.upload_versions.sole.file.download
  end

  test "a title chosen by hand is kept" do
    @file.update!(title: "Contrat du chalet")
    convert
    with_converter("%PDF-1.7 x") { perform_enqueued_jobs(only: UploadPdfConversionJob) }
    assert_equal "Contrat du chalet", read["title"]
  end

  test "a failed conversion leaves the Word file alone and can be asked again" do
    convert
    with_converter(-> { raise OfficeToPdf::Failure, "no" }) { perform_enqueued_jobs(only: UploadPdfConversionJob) }
    upload = read
    assert_equal "Contrat.docx", upload["title"]
    assert_empty upload["versions"]
    assert_equal "failed", upload.dig("pdf_conversion", "state")
    assert_enqueued_jobs(1, only: UploadPdfConversionJob) { convert }
  end

  test "a version sent meanwhile wins" do
    convert
    upload = @file.recordable
    newer = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("newer"), filename: "Contrat v2.docx", content_type: Upload::WORD_TYPE)
    swap = -> { Upload.find(upload.id).replace_with!(newer, author: @user) && "%PDF-1.7 x" }
    with_converter(swap) { perform_enqueued_jobs(only: UploadPdfConversionJob) }
    assert_equal newer, upload.reload.file.blob
    assert_equal 1, upload.upload_versions.count
  end

  test "a conversion lost on the way reads as failed" do
    @file.recordable.update!(pdf_conversion_requested_at: 11.minutes.ago)
    assert_equal "failed", read.dig("pdf_conversion", "state")
  end

  test "only a Word file, and only for who sees it" do
    convert(add_file("Plan.png", "image/png"))
    assert_response :unprocessable_content
    assert_equal "not_convertible", response.parsed_body.dig("error", "code")

    folder = Recording.compose!(bucket: @root.bucket, creator: @user, parent: @root, recordable: Vault.new, title: "Bureau")
    @file.update!(parent: folder)
    VaultGroupGrant.create!(recording: folder, group: Group.create!(hub: @hub, name: "Bureau seul"))
    convert
    assert_response :not_found
  end
end
