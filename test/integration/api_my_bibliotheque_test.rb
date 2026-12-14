# frozen_string_literal: true

require "test_helper"

class ApiMyBibliothequeTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @headers = auth(@user)
  end

  test "GET root lists the library for an active member" do
    get "/api/v1/my/bibliotheque", headers: @headers
    assert_response :success
    corps = JSON.parse(response.body)["bibliotheque"]
    assert corps["root"]
    assert corps["writable"]
    assert_kind_of Array, corps["items"]
  end

  test "member who left is forbidden" do
    enrollment = @user.member.member_enrollments.find_by!(hub: @hub)
    enrollment.update!(left_on: Date.current - 1, leave_reason: "demission")
    get "/api/v1/my/bibliotheque", headers: @headers
    assert_response :forbidden
  end

  test "create folder, restrict to group, hide from other member" do
    post "/api/v1/my/bibliotheque/dossiers",
         params: { title: "Bureau" },
         headers: @headers, as: :json
    assert_response :created
    dossier_id = JSON.parse(response.body).dig("dossier", "id")

    groupe = Group.create!(hub: @hub, name: "Comité")
    GroupMembership.create!(group: groupe, user: @user)
    patch "/api/v1/my/bibliotheque/dossiers/#{dossier_id}",
          params: { group_ids: [ groupe.id ] },
          headers: @headers, as: :json
    assert_response :success

    get "/api/v1/my/bibliotheque/dossiers/#{dossier_id}", headers: auth(users(:two))
    assert_response :not_found
  end

  test "create document and cloud link in a folder" do
    page = BibliothequeDuHub.new(@user, @hub)
    root_id = page.library.root_recording_id

    post "/api/v1/my/bibliotheque/documents",
         params: { parent_id: root_id, title: "Charte", body: "<p>Bienvenue</p>" },
         headers: @headers, as: :json
    assert_response :created
    doc_id = JSON.parse(response.body).dig("document", "id")

    get "/api/v1/my/bibliotheque/documents/#{doc_id}", headers: @headers
    assert_response :success
    assert_includes JSON.parse(response.body).dig("document", "body_html").to_s, "Bienvenue"

    post "/api/v1/my/bibliotheque/cloud_links",
         params: { parent_id: root_id, url: "https://drive.google.com/file/d/abc", title: "Devis" },
         headers: @headers, as: :json
    assert_response :created
    assert_equal "cloud_link", JSON.parse(response.body).dig("cloud_link", "type")
  end

  test "importer moves a project vault document into the library" do
    project = Project.create!(hub: @hub, name: "Migration", kind: "circle", creator: @user)
    project.project_memberships.create!(user: @user)
    vault = project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    doc = Document.post!(vault, creator: @user, title: "Statuts", body: "<p>ASBL</p>", notify: "none")
    root_id = Library.ensure_for!(@hub, creator: @user).root_recording_id

    post "/api/v1/my/bibliotheque/importer",
         params: { recording_id: doc.id, parent_id: root_id },
         headers: @headers, as: :json
    assert_response :success
    item = JSON.parse(response.body)["item"]
    assert_equal doc.id, item["id"]
    assert_equal "document", item["type"]

    doc.reload
    assert_equal "Library", doc.bucket_type
    assert_equal root_id, doc.parent_id
  end

  test "importer refuses a non-vault recording" do
    project = Project.create!(hub: @hub, name: "Fil", kind: "circle", creator: @user)
    project.project_memberships.create!(user: @user)
    board = project.install_tool!(kind: "message_board", name: "Fil", creator: @user).root_recording
    message = Recording.compose!(bucket: project, creator: @user, parent: board, recordable: Message.new, title: "Hello")
    root_id = Library.ensure_for!(@hub, creator: @user).root_recording_id

    post "/api/v1/my/bibliotheque/importer",
         params: { recording_id: message.id, parent_id: root_id },
         headers: @headers, as: :json
    assert_response :not_found
  end

  private

  def auth(user)
    token = ApiToken.create!(user: user, hub: @hub, name: "test-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s, "Accept" => "application/json" }
  end
end
