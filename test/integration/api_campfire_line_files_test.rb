require "test_helper"

# 2026-12-02 — the chat lines API hands over the file posted with a line (the
# paper clip) and its voice note, in the usual FileDownload block: Terranova
# copies a project chat with its files, and a file-only line no longer arrives
# empty.
class ApiCampfireLineFilesTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    Membership.find_or_create_by!(user: @user, hub: @hub) { |m| m.role = "member" }
    @token = ApiToken.create!(user: @user, hub: @hub, name: "test", scopes: %w[projecto])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @project = Project.create!(hub: @hub, name: "Chiny", kind: "design", creator: @user)
    @project.project_memberships.create!(user: @user)
    @channel = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user).root_recording
    @lines = @channel.recordable.lines
  end

  def api_lines
    get "/api/v1/recordings/#{@channel.id}/lines", headers: @auth
    assert_response :success
    response.parsed_body["lines"].index_by { |line| line["id"] }
  end

  test "a line with a file carries its file block, a text line carries null" do
    text = @lines.create!(creator: @user, body: "Voilà la parcelle")
    file = @lines.new(creator: @user)
    file.attachment.attach(io: file_fixture("facture.png").open, filename: "parcelle.png", content_type: "image/png")
    file.save!

    rows = api_lines
    block = rows[file.id]["attachment"]
    assert_equal "parcelle.png", block["filename"]
    assert_equal "image/png", block["content_type"]
    assert_equal file.attachment.blob.byte_size, block["byte_size"]
    assert_equal file.attachment.blob.checksum, block["checksum"]
    assert_match %r{\Ahttp://www\.example\.com/rails/active_storage/blobs/}, block["download_url"]
    assert_in_delta FileDownload::TTL.from_now, Time.zone.parse(block["expires_at"]), 5
    assert_nil rows[file.id]["voice_note"]
    assert_nil rows[text.id]["attachment"]
  end

  test "a voice note carries its file block" do
    line = @lines.new(creator: @user)
    line.voice_note.attach(io: file_fixture("note.mp3").open, filename: "note.mp3", content_type: "audio/mpeg")
    line.save!

    block = api_lines[line.id]["voice_note"]
    assert_equal "note.mp3", block["filename"]
    assert_equal "audio/mpeg", block["content_type"]
  end

  test "the download_url fetches the very file without a token" do
    line = @lines.new(creator: @user)
    line.attachment.attach(io: file_fixture("document.pdf").open, filename: "offre.pdf", content_type: "application/pdf")
    line.save!
    block = api_lines[line.id]["attachment"]

    get URI(block["download_url"]).request_uri
    follow_redirect! while response.redirect?
    assert_response :success
    assert_equal block["checksum"], Digest::MD5.base64digest(response.body)
  end

  test "the spec says lines carry their attachment" do
    summary = OpenapiGenerator.call.dig("paths", "/recordings/{recording_id}/lines", "get", "summary")
    assert_match "attachment", summary
    assert_match "voice_note", summary
  end
end
