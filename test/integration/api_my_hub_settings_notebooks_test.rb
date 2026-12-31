require "test_helper"

# v2 (C8, part B): the carnets in hub settings, in React. Three reads
# (`/my/hub/settings/notebooks`, `notebook-team`, `notebook-requests`), the
# writes are the existing API. Every object stays bound to the hub: another
# hub's carnet or request is a 404, never a write.
class ApiMyHubSettingsNotebooksTest < ActionDispatch::IntegrationTest
  BASE = "/api/v1/my/hub/settings".freeze
  SAME_ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @admin = users(:one)
    @hub = hubs(:wallonie)
    @one = members(:one_member)
    @two = members(:two_member)
    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def pdf = fixture_file_upload("document.pdf", "application/pdf")

  def notebook!(title, publish:, authors: [ @one.id ], hub: @hub)
    hub.notebooks.new(created_by: @admin).tap { _1.apply({ title: title, description: "<p>Greffer.</p>" }, pdf: pdf, author_ids: authors, publish: publish) }
  end

  test "a member who is not admin: 403 on each read" do
    sign_in_as users(:two)
    post switch_hub_path(@hub)
    %w[notebooks notebook-team notebook-requests].each do |screen|
      get "#{BASE}/#{screen}"
      assert_response :forbidden, screen
    end
  end

  test "the navigation and the dashboard tile lead to the v2 screens" do
    get "#{BASE}/notebooks"
    entries = json["hub_settings_notebooks"]["navigation"].flat_map { |g| g["entries"] }.to_h { |e| [ e["key"], [ e["label"], e["url"] ] ] }
    assert_equal [ "Carnets", "/app/hub/settings/notebooks" ], entries["notebooks"]
    assert_equal [ "Équipe éditoriale", "/app/hub/settings/notebook-team" ], entries["notebook_team"]
    assert_equal [ "Sujets demandés", "/app/hub/settings/notebook-requests" ], entries["notebook_requests"]
    get "/hub_settings?ancienne=1"
    assert_select "a[data-testid=hub-settings-notebooks-link][href='/app/hub/settings/notebooks']"
  end

  test "Carnets: proposals, drafts and online carnets, declined; never another hub's" do
    online = notebook!("La greffe", publish: true, authors: [ @two.id, @one.id ])
    online.record_read!(@one)
    draft = notebook!("Les mares", publish: false)
    proposal = @hub.notebooks.create!(title: "Les haies", proposed_by: @one)
    elsewhere = notebook!("Ailleurs", publish: true, hub: hubs(:catalunya))
    @hub.notebook_requests.create!(member: @one, title: "Les champignons")

    get "#{BASE}/notebooks"
    assert_response :success
    n = json["hub_settings_notebooks"]
    assert_equal 1, n["open_requests"]
    assert_equal [ proposal.id ], n["proposals"].map { _1["id"] }
    assert_equal "/app/member/notebooks/workshop#notebook-#{proposal.id}", n["proposals"][0]["workshop_url"]
    assert_match(/\AProposé par One le /, n["proposals"][0]["proposed_label"])
    ids = n["notebooks"].map { _1["id"] }
    assert_equal [ draft.id, online.id ], ids, "drafts first, then online"
    assert_not_includes ids, elsewhere.id
    g = n["notebooks"].find { _1["id"] == online.id }
    assert_equal [ @two.id, @one.id ], g["author_ids"], "the order the authors sign in"
    assert_equal "Par Two et One", g["authors_label"]
    assert g["published"]
    assert_match(/\AEn ligne depuis le /, g["state_label"])
    assert_match(/\A1 lecteur · 1 ouverture · dernière le /, g["stats_label"])
    assert_equal "document.pdf", g["pdf"]["filename"]
    assert g["pdf"]["size_label"].present?
    assert_includes g["description"], "Greffer.", "the rich text, as HTML for the editor"
    assert_equal "Greffer.", g["description_text"]
    d = n["notebooks"].find { _1["id"] == draft.id }
    assert_equal [ "Brouillon", nil ], d.values_at("state_label", "stats_label")
    assert_includes n["candidates"].map { _1["id"] }, @two.id
  end

  test "publishing a proposal without its PDF is a 422 with the model's message, never a 500" do
    proposal = @hub.notebooks.create!(title: "Les haies", proposed_by: @one)
    patch "/api/v1/hub_settings/notebooks/#{proposal.id}/publish", headers: SAME_ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid", json["error"]["code"]
    assert json["error"]["messages"].any? { _1.include?("Fichier PDF") }
    assert_not proposal.reload.published?
  end

  test "another hub's carnet or request is a 404, never a write" do
    elsewhere = notebook!("Ailleurs", publish: true, hub: hubs(:catalunya))
    patch "/api/v1/hub_settings/notebooks/#{elsewhere.id}/unpublish", headers: SAME_ORIGIN, as: :json
    assert_response :not_found
    assert elsewhere.reload.published?
    request = NotebookRequest.create!(hub: hubs(:catalunya), title: "Ailleurs")
    patch "/api/v1/hub_settings/notebook_requests/#{request.id}/close", headers: SAME_ORIGIN, as: :json
    assert_response :not_found
    assert_equal "open", request.reload.status
  end

  test "Équipe éditoriale: candidates and both roles" do
    NotebookTeamMember.assign!(@hub, "reviewer", [ @one.id, @two.id ])
    NotebookTeamMember.assign!(@hub, "designer", [ @two.id ])
    get "#{BASE}/notebook-team"
    t = json["hub_settings_notebook_team"]
    assert_equal [ @one.id, @two.id ].sort, t["reviewer_ids"].sort
    assert_equal [ @two.id ], t["designer_ids"]
    assert_includes t["candidates"].map { _1["id"] }, @one.id
  end

  test "Sujets demandés: open ones by votes with their labels, resolved ones with their state" do
    notebook = notebook!("La greffe", publish: true)
    asked = @hub.notebook_requests.create!(member: @one, title: "Les champignons")
    done = @hub.notebook_requests.create!(member: nil, title: "La greffe")
    done.fulfill!(notebook)
    get "#{BASE}/notebook-requests"
    r = json["hub_settings_notebook_requests"]
    o = r["open"].sole
    assert_equal [ asked.id, "Les champignons" ], o.values_at("id", "title")
    assert_equal "#{asked.votes_count} #{I18n.t("carnets.admin.requests.votes", count: asked.votes_count)}", o["votes_label"]
    assert_match(/\ADemandé par One le /, o["asked_label"])
    assert_equal [ { "id" => done.id, "title" => "La greffe", "state_label" => I18n.t("carnets.admin.requests.state_fulfilled", title: "La greffe") } ], r["resolved"]
    assert_equal [ { "id" => notebook.id, "title" => "La greffe" } ], r["published_notebooks"]
  end

  test "a carnet's PDF comes only from a direct upload reserved by me for this hub, also at publish_design" do
    notebook = notebook!("Les mares", publish: false)
    stray = ActiveStorage::Blob.create_and_upload!(io: file_fixture("document.pdf").open, filename: "ailleurs.pdf", content_type: "application/pdf")
    patch "/api/v1/hub_settings/notebooks/#{notebook.id}/step", headers: SAME_ORIGIN, params: { step: "publish_design", pdf: stray.signed_id }, as: :json
    assert_response :unprocessable_content
    assert_equal({ "code" => "invalid_signed_id", "field" => "pdf" }, json["error"])
    patch "/api/v1/hub_settings/notebooks/#{notebook.id}", headers: SAME_ORIGIN, params: { notebook: { pdf: stray.signed_id } }, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", json.dig("error", "code")
    assert_equal "document.pdf", notebook.reload.pdf.filename.to_s, "the PDF in place did not move"
  end
end
