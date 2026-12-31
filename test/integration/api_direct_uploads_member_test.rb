require "test_helper"

# v2 : l'ENVOI DE FICHIERS PAR LA SESSION DU PORTAIL (un membre, sans `User`).
# `POST /api/v1/direct_uploads` réserve le blob AU NOM DU MEMBRE, pour un usage
# réel de l'espace membre (`ApiDirectUpload::MEMBER_PURPOSES`), et lui seul le
# rattache, à cet usage. Ce que ce banc gèle :
# - réserver, PUT les octets, rattacher (avatar, photo d'annonce) : réussi ;
# - le blob porte le membre et l'usage, pas un `User` ;
# - le signed_id d'un autre membre, d'une équipe, d'un autre hub, ou réservé pour
#   un autre usage : refusé ;
# - un usage qui n'est pas celui d'un membre (ou aucun) : 422 invalid_purpose ;
# - la prise d'identité : 403 impersonation_refused ; l'écriture exige la même origine ;
# - la même borne de taille que l'équipe ; la cadence est limitée (429).
# Personnes fictives.
class ApiDirectUploadsMemberTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze
  PNG = File.binread(Rails.root.join("test/fixtures/files/avatar.png")).freeze

  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @member = member!("camille.envoi@exemple.org", "Camille Envoi")
    @other_one = member!("lea.envoi@exemple.org", "Léa Envoi")
  end

  teardown do
    ApiDirectUpload::Cadence.backend = nil
    MySemisto::AuthThrottle.reset!
  end

  def member!(email, name)
    m = Member.create!(email: email, name: name, locale: "fr", portal_enabled: true)
    MemberEnrollment.create!(member: m, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    m
  end

  def json = JSON.parse(response.body)
  def code = json.dig("error", "code")

  def enter(member = @member)
    cookies.delete(:my_semisto_session)
    cookies.delete(:my_semisto_impersonation)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
    assert cookies[:my_semisto_session].present?
  end

  def book(bytes = PNG, purpose: "member_avatar", filename: "photo.png", byte_size: nil, content_type: "image/png")
    post "/api/v1/direct_uploads", as: :json, headers: ORIGIN,
         params: { filename: filename, byte_size: byte_size || bytes.bytesize, checksum: Digest::MD5.base64digest(bytes),
                   content_type: content_type, purpose: purpose }.compact
  end

  def send_out(bytes = PNG, **options)
    book(bytes, **options)
    assert_response :created, response.body
    r = json
    put r["upload_url"], params: bytes, headers: r["headers"]
    assert_response :no_content
    r["signed_id"]
  end

  test "réserver, envoyer les octets et rattacher l'avatar : une session du portail sans User y arrive" do
    assert_nil @member.user
    enter
    signed_id = send_out
    blob = ActiveStorage::Blob.find_signed(signed_id)
    owner = blob.metadata["api_upload"]
    assert_equal({ "member_id" => @member.id, "hub_id" => @hub.id, "purpose" => "member_avatar" }, owner)

    patch "/api/v1/my/profile", params: { avatar: signed_id }, as: :json, headers: ORIGIN
    assert_response :success, response.body
    assert @member.reload.avatar_image.attached?
  end

  test "la photo d'une annonce se réserve et se rattache de même, pour son usage" do
    enter
    signed_id = send_out(purpose: "marketplace_photo")
    post "/api/v1/my/marketplace/listings", as: :json, headers: ORIGIN,
         params: { kind: "product", title: "Greffons de pommier", price_semos: "2", unit: "le greffon", stock: "10",
                   location_kind: "pickup", location: "Namur", forest_garden_pledge: true, photos: [ signed_id ] }
    assert_response :created, response.body
    assert_equal 1, MarketplaceListing.find(json.dig("marketplace_listing", "id")).photos.count
  end

  test "le signed_id d'un autre membre ne se rattache pas" do
    enter(@other_one)
    signed_id = send_out
    enter(@member)
    patch "/api/v1/my/profile", params: { avatar: signed_id }, as: :json, headers: ORIGIN
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", code
    assert_not @member.reload.avatar_image.attached?
  end

  test "un blob réservé pour un usage ne se rattache pas à un autre" do
    enter
    signed_id = send_out(purpose: "expense_receipt")
    patch "/api/v1/my/profile", params: { avatar: signed_id }, as: :json, headers: ORIGIN
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", code
  end

  test "un blob réservé par l'équipe, ou d'un autre hub, ne se rattache pas à un membre" do
    team = users(:one)
    blob = ApiDirectUpload.reserve!(user: team, hub: @hub, filename: "a.png", byte_size: PNG.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(PNG), content_type: "image/png")
    blob.upload(StringIO.new(PNG))
    other_hub = ApiDirectUpload.reserve!(member: @member, hub: hubs(:catalunya), filename: "b.png", byte_size: PNG.bytesize,
                                         checksum: OpenSSL::Digest::MD5.base64digest(PNG), content_type: "image/png",
                                         purpose: "member_avatar")
    other_hub.upload(StringIO.new(PNG))
    enter
    [ blob, other_hub ].each do |b|
      patch "/api/v1/my/profile", params: { avatar: b.signed_id }, as: :json, headers: ORIGIN
      assert_response :unprocessable_content
      assert_equal "invalid_signed_id", code
    end
  end

  test "un blob réservé par un membre ne se rattache pas sous une session d'équipe" do
    blob = ApiDirectUpload.reserve!(member: @member, hub: @hub, filename: "a.png", byte_size: PNG.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(PNG), content_type: "image/png",
                                    purpose: "member_avatar")
    blob.upload(StringIO.new(PNG))
    assert_raises(ApiDirectUpload::Refused) do
      ApiDirectUpload.blob_for!(blob.signed_id, user: users(:one), hub: @hub, purpose: "member_avatar")
    end
  end

  test "un usage qui n'est pas celui d'un membre, ou aucun usage, est refusé" do
    enter
    [ "project_upload", "n_importe_quoi", nil ].each do |purpose|
      book(purpose: purpose)
      assert_response :unprocessable_content, purpose.inspect
      assert_equal "invalid_purpose", code
    end
  end

  # Un formateur « portail seul » : une fiche membre liée par son contact, aucun `User`.
  def activity_he_trains(member = @member, name: "Taille douce")
    activity = Project.create!(hub: @hub, name: name, kind: "academy", creator: users(:one), academy_status: "confirmed",
                               starts_on: Date.new(2027, 1, 20), ends_on: Date.new(2027, 1, 20))
    contact = Contact.create!(hub: @hub, kind: "person", first_name: "Camille", last_name: "Envoi", email: member.email, member: member)
    activity.update!(facilitator_ids: [ contact.id ])
    activity
  end

  test "un formateur sans compte d'équipe dépose un document de formation : réserver, envoyer, déposer" do
    assert_nil @member.user
    activity = activity_he_trains
    enter
    text = "Programme fictif de la journée"
    signed_id = send_out(text, purpose: "training_document", filename: "programme.txt")
    assert_equal({ "member_id" => @member.id, "hub_id" => @hub.id, "purpose" => "training_document" },
                 ActiveStorage::Blob.find_signed(signed_id).metadata["api_upload"])

    assert_difference -> { TrainingDocument.count }, 1 do
      post "/api/v1/my/activities/#{activity.id}/documents", params: { files: [ signed_id ], name: "Programme" }, as: :json, headers: ORIGIN
    end
    assert_response :created, response.body
    document = TrainingDocument.find_by!(name: "Programme")
    assert_equal "trainer", document.uploaded_by
    assert document.file.attached?
  end

  test "un document de formation réservé par un membre ne se rattache qu'à une activité qu'il forme, et lui seul" do
    activity = activity_he_trains
    other_activity = Project.create!(hub: @hub, name: "Pas la sienne", kind: "academy", creator: users(:one), academy_status: "confirmed")
    enter
    signed_id = send_out("Fichier fictif", purpose: "training_document", filename: "a.txt")

    post "/api/v1/my/activities/#{other_activity.id}/documents", params: { files: [ signed_id ] }, as: :json, headers: ORIGIN
    assert_response :not_found, "il ne forme pas cette activité"
    assert_equal 0, TrainingDocument.count

    enter(@other_one)
    post "/api/v1/my/activities/#{activity.id}/documents", params: { files: [ signed_id ] }, as: :json, headers: ORIGIN
    assert_response :not_found, "l'autre membre ne forme pas non plus cette activité"

    activity_he_trains(@other_one, name: "Celle de Léa").then do |a_lea|
      post "/api/v1/my/activities/#{a_lea.id}/documents", params: { files: [ signed_id ] }, as: :json, headers: ORIGIN
      assert_response :unprocessable_content
      assert_equal "invalid_signed_id", code, "le blob d'un autre membre ne s'attache pas, même à sa propre activité"
    end
    assert_equal 0, TrainingDocument.count
  end

  test "un document de formation réservé pour un autre usage ne se rattache pas, et la borne est celle de la v1 (200 Mo)" do
    activity = activity_he_trains
    enter
    signed_id = send_out(purpose: "expense_receipt")
    post "/api/v1/my/activities/#{activity.id}/documents", params: { files: [ signed_id ] }, as: :json, headers: ORIGIN
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", code

    book(purpose: "training_document", byte_size: TrainingDocument::MAX_FILE_BYTES)
    assert_response :created
    book(purpose: "training_document", byte_size: TrainingDocument::MAX_FILE_BYTES + 1)
    assert_response :unprocessable_content
    assert_equal "too_large", code
    assert_equal TrainingDocument::MAX_FILE_BYTES, json.dig("error", "max_bytes")
  end

  test "un membre qui ne forme aucune activité de ce hub ne réserve pas de document de formation" do
    enter
    book(purpose: "training_document")
    assert_response :unprocessable_content
    assert_equal "invalid_purpose", code

    # Il forme dans un autre hub : pas dans celui de la réservation.
    other_hub = hubs(:catalunya)
    activity = Project.create!(hub: other_hub, name: "Ailleurs", kind: "academy", creator: users(:one), academy_status: "confirmed")
    contact = Contact.create!(hub: other_hub, kind: "person", first_name: "Camille", last_name: "Envoi", email: @member.email, member: @member)
    activity.update!(facilitator_ids: [ contact.id ])
    book(purpose: "training_document")
    assert_response :unprocessable_content
    assert_equal "invalid_purpose", code

    activity_he_trains
    book(purpose: "training_document")
    assert_response :created
  end

  # L'atelier des carnets : le PDF mis en forme, réservé par qui la v1 laisse publier.
  def notebook_being_formatted
    notebook = Notebook.propose(member: @other_one, hub: @hub, attributes: { title: "Les haies fruitières", description: "<div>Planter une haie.</div>" })
    notebook.approve_topic!
    notebook.submit_manuscript!(fixture_file_upload("document.pdf", "application/pdf"))
    notebook.approve_manuscript!
    assert_equal "in_design", notebook.reload.stage
    notebook
  end

  def send_pdf
    send_out(File.binread(file_fixture("document.pdf")), purpose: "notebook_pdf", filename: "document.pdf", content_type: "application/pdf")
  end

  test "un graphiste sans compte d'équipe publie le PDF d'un carnet : réserver notebook_pdf, puis publier" do
    assert_nil @member.user
    notebook = notebook_being_formatted
    NotebookTeamMember.assign!(@hub, :designer, [ @member.id ])
    enter
    signed_id = send_pdf
    assert_equal({ "member_id" => @member.id, "hub_id" => @hub.id, "purpose" => "notebook_pdf" },
                 ActiveStorage::Blob.find_signed(signed_id).metadata["api_upload"])

    patch "/api/v1/my/notebooks/workshop/#{notebook.id}/publish", params: { pdf: signed_id }, as: :json, headers: ORIGIN
    assert_response :success, response.body
    assert notebook.reload.published?
    assert notebook.pdf.attached?
  end

  test "le PDF d'atelier ne se réserve que pour qui publie (graphiste ou admin d'un hub), comme la v1" do
    enter
    book(purpose: "notebook_pdf", content_type: "application/pdf")
    assert_response :unprocessable_content
    assert_equal "invalid_purpose", code

    # Un relecteur ne publie pas : la v1 ne lui laisse pas déposer de PDF.
    NotebookTeamMember.assign!(@hub, :reviewer, [ @member.id ])
    book(purpose: "notebook_pdf", content_type: "application/pdf")
    assert_response :unprocessable_content
    assert_equal "invalid_purpose", code

    NotebookTeamMember.assign!(@hub, :designer, [ @member.id ])
    book(purpose: "notebook_pdf", content_type: "application/pdf")
    assert_response :created
  end

  test "un admin de hub, en portail seul et sans être graphiste, réserve notebook_pdf comme en v1" do
    admin = users(:one).member
    admin.update!(portal_enabled: true)
    MemberEnrollment.create!(member: admin, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date) unless admin.member_enrollments.exists?(hub: @hub)
    assert_not NotebookTeamMember.designers.exists?(member: admin)
    enter(admin)
    book(purpose: "notebook_pdf", content_type: "application/pdf")
    assert_response :created, response.body
    assert_equal "notebook_pdf", ActiveStorage::Blob.find_signed(json["signed_id"]).metadata.dig("api_upload", "purpose")
  end

  test "un PDF d'atelier ne se rattache qu'à la publication, par le graphiste qui l'a réservé" do
    notebook = notebook_being_formatted
    NotebookTeamMember.assign!(@hub, :designer, [ @member.id ])
    enter
    signed_id = send_pdf

    # Un autre usage : le même blob ne sert pas d'avatar.
    patch "/api/v1/my/profile", params: { avatar: signed_id }, as: :json, headers: ORIGIN
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", code

    # Un autre membre, même graphiste, ne peut pas réclamer le blob de celui-ci.
    third_party = member!("noa.envoi@exemple.org", "Noa Envoi")
    NotebookTeamMember.assign!(@hub, :designer, [ @member.id, third_party.id ])
    enter(third_party)
    patch "/api/v1/my/notebooks/workshop/#{notebook.id}/publish", params: { pdf: signed_id }, as: :json, headers: ORIGIN
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", code
    assert_not notebook.reload.published?
  end

  test "la prise d'identité ne dépose aucun document de formation" do
    activity = activity_he_trains
    get "/my/auth/verify", params: { token: MySemisto::Token.generate_impersonation_token(@member) }
    post "/api/v1/my/activities/#{activity.id}/documents", params: { files: [ "x" ] }, as: :json, headers: ORIGIN
    assert_response :forbidden
    assert_equal "impersonation_refused", code
  end

  test "la prise d'identité ne réserve rien" do
    get "/my/auth/verify", params: { token: MySemisto::Token.generate_impersonation_token(@member) }
    assert cookies[:my_semisto_impersonation].present?
    book
    assert_response :forbidden
    assert_equal "impersonation_refused", code
  end

  test "l'écriture exige la même origine" do
    enter
    post "/api/v1/direct_uploads", as: :json,
         params: { filename: "a.png", byte_size: 10, checksum: "x", purpose: "member_avatar" }
    assert_response :forbidden
    assert_equal "cross_origin", code
  end

  test "la taille maximale est celle de l'équipe" do
    enter
    book(byte_size: ApiDirectUpload::MAX_BYTES + 1)
    assert_response :unprocessable_content
    assert_equal "too_large", code
    assert_equal ApiDirectUpload::MAX_BYTES, json.dig("error", "max_bytes")
  end

  test "les réservations d'un membre sont limitées en cadence" do
    ApiDirectUpload::Cadence.backend = ActiveSupport::Cache::MemoryStore.new
    enter
    ApiDirectUpload::MEMBER_RESERVATIONS_PER_WINDOW.times do
      book
      assert_response :created
    end
    book
    assert_response :too_many_requests
    assert_equal "rate_limited", code
    enter(@other_one)
    book
    assert_response :created, "la limite est par membre"
  end

  test "une session d'équipe réserve toujours comme avant, avec ou sans usage" do
    sign_in_as users(:one)
    post "/api/v1/direct_uploads", as: :json, headers: ORIGIN,
         params: { filename: "a.png", byte_size: PNG.bytesize, checksum: Digest::MD5.base64digest(PNG) }
    assert_response :created, response.body
    assert_equal users(:one).id, ActiveStorage::Blob.find_signed(json["signed_id"]).metadata.dig("api_upload", "user_id")
  end
end
