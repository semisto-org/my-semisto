require "test_helper"

# v2 : l'onglet « Documents » d'une session (`GET|POST /api/v1/my/academy/sessions/:id/documents`),
# jumeau de l'écran v1 `participant_lists/:id/documents`. Même ordre que la v1
# (généraux, puis une section par séance), même dépôt (`TrainingDocumentDeposit`),
# les fichiers arrivant par l'envoi direct de l'API.
class ApiAcademySessionDocumentsTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @member = users(:two) # simple membre du hub, sans grant
    @activity = Project.create!(hub: @hub, name: "Concevoir sa forêt comestible", kind: "academy", creator: @admin,
                                access: "invite_only", starts_on: Date.new(2026, 11, 14))
    [ @admin, @member ].each { |u| @activity.project_memberships.create!(user: u) }
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @admin).root_recording
    @we2 = seance!("Week-end 2", Time.zone.local(2026, 12, 5, 9))
    @we1 = seance!("Week-end 1", Time.zone.local(2026, 11, 14, 9))
    @empty = seance!("Week-end 3", Time.zone.local(2027, 1, 9, 9))
  end

  def seance!(title, start)
    Recording.compose!(bucket: @activity, creator: @admin,
                       recordable: ScheduleEntry.new(starts_at: start, ends_at: start + 8.hours), title: title)
  end

  def deposer!(name, seance: nil, par: "team", le: Time.current)
    document = TrainingDocument.new(name: name, schedule_entry_id: seance&.recordable_id, uploaded_by: par, uploaded_at: le)
    document.file.attach(io: StringIO.new("%PDF-1.4 exemple"), filename: "#{name}.pdf", content_type: "application/pdf")
    Recording.compose!(bucket: @activity, creator: @admin, recordable: document, title: name)
  end

  def signed_upload(name = "plan.pdf", par: @member, hub: @hub, purpose: nil)
    owner = { "user_id" => par.id, "hub_id" => hub.id }
    owner["purpose"] = purpose if purpose
    ActiveStorage::Blob.create_and_upload!(io: StringIO.new("%PDF-1.4 plan"), filename: name, content_type: "application/pdf",
                                           metadata: { "api_upload" => owner }).signed_id
  end

  def connected!(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def read
    get "/api/v1/my/academy/sessions/#{@list.id}/documents"
    assert_response :success
    JSON.parse(response.body)["academy_session_documents"]
  end

  def corps = JSON.parse(response.body)

  test "a member without any grant reads the general documents first, then each session chronologically" do
    deposer!("Plan d'accès", le: 2.days.ago)
    deposer!("Liste de matériel", le: 1.day.ago)
    deposer!("Support WE2", seance: @we2)
    deposer!("Support WE1", seance: @we1, par: "trainer")
    connected!(@member)

    d = read
    assert d["can_write"]
    assert_equal 4, d["total"]
    assert_equal [ "Généraux", "Week-end 1", "Week-end 2" ], d["groups"].map { |g| g["title"] }, "a session without documents makes no group"
    assert_equal [ "Liste de matériel", "Plan d'accès" ], d["groups"].first["documents"].map { |x| x["name"] }, "newest first"
    trainer = d["groups"][1]["documents"].first
    assert_equal [ "trainer", "Formateur" ], trainer.values_at("origin", "origin_label")
    assert_match %r{\A/rails/active_storage/blobs/}, trainer["download_url"]
    assert_predicate trainer["bytes"], :positive?
    assert_equal [ @we1.recordable_id, @we2.recordable_id, @empty.recordable_id ], d["sessions"].map { |s| s["id"] }
    assert_equal "/app/academy/sessions/#{@list.id}/documents", d.dig("entete", "onglets").find { |o| o["cle"] == "documents" }["url"]
  end

  test "documents of a session in the trash fall back to the general group" do
    deposer!("Support WE2", seance: @we2)
    @we2.trash!
    connected!(@member)

    d = read
    assert_equal [ [ "Généraux", [ "Support WE2" ] ] ], d["groups"].map { |g| [ g["title"], g["documents"].map { |x| x["name"] } ] }
  end

  test "a deposit from direct uploads composes team documents, attached to a session" do
    connected!(@member)
    assert_difference -> { TrainingDocument.count }, 2 do
      post "/api/v1/my/academy/sessions/#{@list.id}/documents", headers: ORIGIN, as: :json,
           params: { files: [ signed_upload("a.pdf"), signed_upload("b.pdf") ], session_id: @we1.recordable_id }
    end
    assert_response :created
    assert_equal 2, corps["count"]
    docs = TrainingDocuments.for(@activity)
    assert_equal %w[a.pdf b.pdf], docs.map(&:name).sort
    assert docs.all? { |x| x.uploaded_by == "team" && x.schedule_entry_id == @we1.recordable_id }
  end

  test "a deposit refuses a file reserved by someone else, a session of another activity, and no file" do
    connected!(@member)
    post "/api/v1/my/academy/sessions/#{@list.id}/documents", headers: ORIGIN, as: :json, params: { files: [ signed_upload(par: @admin) ] }
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", corps.dig("error", "code")

    other = Project.create!(hub: @hub, name: "Autre", kind: "academy", creator: @admin, access: "all_access")
    elsewhere = Recording.compose!(bucket: other, creator: @admin, recordable: ScheduleEntry.new(starts_at: Time.current), title: "Ailleurs")
    post "/api/v1/my/academy/sessions/#{@list.id}/documents", headers: ORIGIN, as: :json,
         params: { files: [ signed_upload ], session_id: elsewhere.recordable_id }
    assert_response :unprocessable_content
    assert_equal [ "deposit_refused", "Cette séance n'appartient pas à cette formation." ], corps["error"].values_at("code", "message")

    post "/api/v1/my/academy/sessions/#{@list.id}/documents", headers: ORIGIN, as: :json, params: { files: [] }
    assert_equal "Choisis au moins un fichier.", corps.dig("error", "message")
    assert_equal 0, TrainingDocument.count
  end

  test "a training_document upload is accepted up to 200 MB; duplicates count once, a file already attached is refused" do
    connected!(@member)
    assert_equal 200.megabytes, read["max_bytes"]
    sign = signed_upload("cours.pdf", purpose: "training_document")
    assert_difference -> { TrainingDocument.count }, 1 do
      post "/api/v1/my/academy/sessions/#{@list.id}/documents", headers: ORIGIN, as: :json, params: { files: [ sign, sign ] }
    end
    assert_response :created
    assert_equal 1, corps["count"]

    assert_no_difference -> { TrainingDocument.count } do
      post "/api/v1/my/academy/sessions/#{@list.id}/documents", headers: ORIGIN, as: :json, params: { files: [ sign ] }
    end
    assert_response :unprocessable_content
    assert_equal "upload_already_used", corps.dig("error", "code")

    post "/api/v1/my/academy/sessions/#{@list.id}/documents", headers: ORIGIN, as: :json,
         params: { files: [ signed_upload("avatar.pdf", purpose: "autre_usage") ] }
    assert_equal "invalid_signed_id", corps.dig("error", "code")
  end

  test "who only reads the session sees the documents but cannot deposit" do
    deposer!("Plan d'accès")
    activity = @activity
    connected!(@member)
    stub_singleton(Project, :accessible_to, ->(*_a, **_k) { Project.none }) do
      stub_singleton(Project, :readable_in_hub, ->(*_a, **_k) { Project.where(id: activity.id) }) do
        d = read
        assert_not d["can_write"]
        assert_empty d["sessions"]
        assert_equal 1, d["total"]
        post "/api/v1/my/academy/sessions/#{@list.id}/documents", headers: ORIGIN, as: :json, params: { files: [ signed_upload ] }
        assert_response :forbidden
        assert_equal "read_only_project", corps.dig("error", "code")
      end
    end
  end

  test "outside the project, another hub, or a list that is not a session: 404" do
    outsider = User.create!(email_address: "personne@exemple.org", password: "secret-long-123", first_name: "Personne", last_name: "Exemple")
    @hub.memberships.create!(user: outsider, role: "member")
    connected!(outsider)
    get "/api/v1/my/academy/sessions/#{@list.id}/documents"
    assert_response :not_found
    post "/api/v1/my/academy/sessions/#{@list.id}/documents", headers: ORIGIN, as: :json, params: { files: [ signed_upload(par: outsider) ] }
    assert_response :not_found

    circle = Project.create!(hub: @hub, name: "Cercle", kind: "circle", creator: @admin, access: "all_access")
    list = circle.install_tool!(kind: "participant_list", name: "Participants", creator: @admin).root_recording
    connected!(@admin)
    get "/api/v1/my/academy/sessions/#{list.id}/documents"
    assert_response :not_found
  end
end
