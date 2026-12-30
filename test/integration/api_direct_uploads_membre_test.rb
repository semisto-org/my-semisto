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
class ApiDirectUploadsMembreTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze
  PNG = File.binread(Rails.root.join("test/fixtures/files/avatar.png")).freeze

  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @membre = membre!("camille.envoi@exemple.org", "Camille Envoi")
    @autre = membre!("lea.envoi@exemple.org", "Léa Envoi")
  end

  teardown do
    ApiDirectUpload::Cadence.backend = nil
    MySemisto::AuthThrottle.reset!
  end

  def membre!(email, name)
    m = Member.create!(email: email, name: name, locale: "fr", portal_enabled: true)
    MemberEnrollment.create!(member: m, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    m
  end

  def json = JSON.parse(response.body)
  def code = json.dig("error", "code")

  def entrer(member = @membre)
    cookies.delete(:my_semisto_session)
    cookies.delete(:my_semisto_impersonation)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
    assert cookies[:my_semisto_session].present?
  end

  def reserver(bytes = PNG, purpose: "member_avatar", filename: "photo.png", byte_size: nil, content_type: "image/png")
    post "/api/v1/direct_uploads", as: :json, headers: ORIGINE,
         params: { filename: filename, byte_size: byte_size || bytes.bytesize, checksum: Digest::MD5.base64digest(bytes),
                   content_type: content_type, purpose: purpose }.compact
  end

  def envoyer(bytes = PNG, **options)
    reserver(bytes, **options)
    assert_response :created, response.body
    r = json
    put r["upload_url"], params: bytes, headers: r["headers"]
    assert_response :no_content
    r["signed_id"]
  end

  test "réserver, envoyer les octets et rattacher l'avatar : une session du portail sans User y arrive" do
    assert_nil @membre.user
    entrer
    signed_id = envoyer
    blob = ActiveStorage::Blob.find_signed(signed_id)
    owner = blob.metadata["api_upload"]
    assert_equal({ "member_id" => @membre.id, "hub_id" => @hub.id, "purpose" => "member_avatar" }, owner)

    patch "/api/v1/my/profile", params: { avatar: signed_id }, as: :json, headers: ORIGINE
    assert_response :success, response.body
    assert @membre.reload.avatar_image.attached?
  end

  test "la photo d'une annonce se réserve et se rattache de même, pour son usage" do
    entrer
    signed_id = envoyer(purpose: "marketplace_photo")
    post "/api/v1/my/marketplace/listings", as: :json, headers: ORIGINE,
         params: { kind: "product", title: "Greffons de pommier", price_semos: "2", unit: "le greffon", stock: "10",
                   location_kind: "pickup", location: "Namur", forest_garden_pledge: true, photos: [ signed_id ] }
    assert_response :created, response.body
    assert_equal 1, MarketplaceListing.find(json.dig("marketplace_listing", "id")).photos.count
  end

  test "le signed_id d'un autre membre ne se rattache pas" do
    entrer(@autre)
    signed_id = envoyer
    entrer(@membre)
    patch "/api/v1/my/profile", params: { avatar: signed_id }, as: :json, headers: ORIGINE
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", code
    assert_not @membre.reload.avatar_image.attached?
  end

  test "un blob réservé pour un usage ne se rattache pas à un autre" do
    entrer
    signed_id = envoyer(purpose: "expense_receipt")
    patch "/api/v1/my/profile", params: { avatar: signed_id }, as: :json, headers: ORIGINE
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", code
  end

  test "un blob réservé par l'équipe, ou d'un autre hub, ne se rattache pas à un membre" do
    team = users(:one)
    blob = ApiDirectUpload.reserve!(user: team, hub: @hub, filename: "a.png", byte_size: PNG.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(PNG), content_type: "image/png")
    blob.upload(StringIO.new(PNG))
    other_hub = ApiDirectUpload.reserve!(member: @membre, hub: hubs(:catalunya), filename: "b.png", byte_size: PNG.bytesize,
                                         checksum: OpenSSL::Digest::MD5.base64digest(PNG), content_type: "image/png",
                                         purpose: "member_avatar")
    other_hub.upload(StringIO.new(PNG))
    entrer
    [ blob, other_hub ].each do |b|
      patch "/api/v1/my/profile", params: { avatar: b.signed_id }, as: :json, headers: ORIGINE
      assert_response :unprocessable_content
      assert_equal "invalid_signed_id", code
    end
  end

  test "un blob réservé par un membre ne se rattache pas sous une session d'équipe" do
    blob = ApiDirectUpload.reserve!(member: @membre, hub: @hub, filename: "a.png", byte_size: PNG.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(PNG), content_type: "image/png",
                                    purpose: "member_avatar")
    blob.upload(StringIO.new(PNG))
    assert_raises(ApiDirectUpload::Refused) do
      ApiDirectUpload.blob_for!(blob.signed_id, user: users(:one), hub: @hub, purpose: "member_avatar")
    end
  end

  test "un usage qui n'est pas celui d'un membre, ou aucun usage, est refusé" do
    entrer
    [ "project_upload", "n_importe_quoi", nil ].each do |purpose|
      reserver(purpose: purpose)
      assert_response :unprocessable_content, purpose.inspect
      assert_equal "invalid_purpose", code
    end
  end

  # Un formateur « portail seul » : une fiche membre liée par son contact, aucun `User`.
  def activite_dont_il_forme(member = @membre, nom: "Taille douce")
    activity = Project.create!(hub: @hub, name: nom, kind: "academy", creator: users(:one), academy_status: "confirmed",
                               starts_on: Date.new(2027, 1, 20), ends_on: Date.new(2027, 1, 20))
    contact = Contact.create!(hub: @hub, kind: "person", first_name: "Camille", last_name: "Envoi", email: member.email, member: member)
    activity.update!(facilitator_ids: [ contact.id ])
    activity
  end

  test "un formateur sans compte d'équipe dépose un document de formation : réserver, envoyer, déposer" do
    assert_nil @membre.user
    activity = activite_dont_il_forme
    entrer
    text = "Programme fictif de la journée"
    signed_id = envoyer(text, purpose: "training_document", filename: "programme.txt")
    assert_equal({ "member_id" => @membre.id, "hub_id" => @hub.id, "purpose" => "training_document" },
                 ActiveStorage::Blob.find_signed(signed_id).metadata["api_upload"])

    assert_difference -> { TrainingDocument.count }, 1 do
      post "/api/v1/my/activities/#{activity.id}/documents", params: { files: [ signed_id ], name: "Programme" }, as: :json, headers: ORIGINE
    end
    assert_response :created, response.body
    document = TrainingDocument.find_by!(name: "Programme")
    assert_equal "trainer", document.uploaded_by
    assert document.file.attached?
  end

  test "un document de formation réservé par un membre ne se rattache qu'à une activité qu'il forme, et lui seul" do
    activity = activite_dont_il_forme
    other_activity = Project.create!(hub: @hub, name: "Pas la sienne", kind: "academy", creator: users(:one), academy_status: "confirmed")
    entrer
    signed_id = envoyer("Fichier fictif", purpose: "training_document", filename: "a.txt")

    post "/api/v1/my/activities/#{other_activity.id}/documents", params: { files: [ signed_id ] }, as: :json, headers: ORIGINE
    assert_response :not_found, "il ne forme pas cette activité"
    assert_equal 0, TrainingDocument.count

    entrer(@autre)
    post "/api/v1/my/activities/#{activity.id}/documents", params: { files: [ signed_id ] }, as: :json, headers: ORIGINE
    assert_response :not_found, "l'autre membre ne forme pas non plus cette activité"

    activite_dont_il_forme(@autre, nom: "Celle de Léa").then do |a_lea|
      post "/api/v1/my/activities/#{a_lea.id}/documents", params: { files: [ signed_id ] }, as: :json, headers: ORIGINE
      assert_response :unprocessable_content
      assert_equal "invalid_signed_id", code, "le blob d'un autre membre ne s'attache pas, même à sa propre activité"
    end
    assert_equal 0, TrainingDocument.count
  end

  test "un document de formation réservé pour un autre usage ne se rattache pas, et la borne est celle de la v1 (200 Mo)" do
    activity = activite_dont_il_forme
    entrer
    signed_id = envoyer(purpose: "expense_receipt")
    post "/api/v1/my/activities/#{activity.id}/documents", params: { files: [ signed_id ] }, as: :json, headers: ORIGINE
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", code

    reserver(purpose: "training_document", byte_size: TrainingDocument::MAX_FILE_BYTES)
    assert_response :created
    reserver(purpose: "training_document", byte_size: TrainingDocument::MAX_FILE_BYTES + 1)
    assert_response :unprocessable_content
    assert_equal "too_large", code
    assert_equal TrainingDocument::MAX_FILE_BYTES, json.dig("error", "max_bytes")
  end

  test "un membre qui ne forme aucune activité de ce hub ne réserve pas de document de formation" do
    entrer
    reserver(purpose: "training_document")
    assert_response :unprocessable_content
    assert_equal "invalid_purpose", code

    # Il forme dans un autre hub : pas dans celui de la réservation.
    other_hub = hubs(:catalunya)
    activity = Project.create!(hub: other_hub, name: "Ailleurs", kind: "academy", creator: users(:one), academy_status: "confirmed")
    contact = Contact.create!(hub: other_hub, kind: "person", first_name: "Camille", last_name: "Envoi", email: @membre.email, member: @membre)
    activity.update!(facilitator_ids: [ contact.id ])
    reserver(purpose: "training_document")
    assert_response :unprocessable_content
    assert_equal "invalid_purpose", code

    activite_dont_il_forme
    reserver(purpose: "training_document")
    assert_response :created
  end

  # L'atelier des carnets : le PDF mis en forme, réservé par qui la v1 laisse publier.
  def carnet_en_mise_en_forme
    notebook = Carnet.propose(member: @autre, hub: @hub, attributes: { title: "Les haies fruitières", description: "<div>Planter une haie.</div>" })
    notebook.approve_topic!
    notebook.submit_manuscript!(fixture_file_upload("document.pdf", "application/pdf"))
    notebook.approve_manuscript!
    assert_equal "in_design", notebook.reload.stage
    notebook
  end

  def envoyer_un_pdf
    envoyer(File.binread(file_fixture("document.pdf")), purpose: "notebook_pdf", filename: "document.pdf", content_type: "application/pdf")
  end

  test "un graphiste sans compte d'équipe publie le PDF d'un carnet : réserver notebook_pdf, puis publier" do
    assert_nil @membre.user
    notebook = carnet_en_mise_en_forme
    CarnetTeamMember.assign!(@hub, :designer, [ @membre.id ])
    entrer
    signed_id = envoyer_un_pdf
    assert_equal({ "member_id" => @membre.id, "hub_id" => @hub.id, "purpose" => "notebook_pdf" },
                 ActiveStorage::Blob.find_signed(signed_id).metadata["api_upload"])

    patch "/api/v1/my/notebooks/workshop/#{notebook.id}/publish", params: { pdf: signed_id }, as: :json, headers: ORIGINE
    assert_response :success, response.body
    assert notebook.reload.published?
    assert notebook.pdf.attached?
  end

  test "le PDF d'atelier ne se réserve que pour qui publie (graphiste ou admin d'un hub), comme la v1" do
    entrer
    reserver(purpose: "notebook_pdf", content_type: "application/pdf")
    assert_response :unprocessable_content
    assert_equal "invalid_purpose", code

    # Un relecteur ne publie pas : la v1 ne lui laisse pas déposer de PDF.
    CarnetTeamMember.assign!(@hub, :reviewer, [ @membre.id ])
    reserver(purpose: "notebook_pdf", content_type: "application/pdf")
    assert_response :unprocessable_content
    assert_equal "invalid_purpose", code

    CarnetTeamMember.assign!(@hub, :designer, [ @membre.id ])
    reserver(purpose: "notebook_pdf", content_type: "application/pdf")
    assert_response :created
  end

  test "un admin de hub, en portail seul et sans être graphiste, réserve notebook_pdf comme en v1" do
    admin = users(:one).member
    admin.update!(portal_enabled: true)
    MemberEnrollment.create!(member: admin, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date) unless admin.member_enrollments.exists?(hub: @hub)
    assert_not CarnetTeamMember.designers.exists?(member: admin)
    entrer(admin)
    reserver(purpose: "notebook_pdf", content_type: "application/pdf")
    assert_response :created, response.body
    assert_equal "notebook_pdf", ActiveStorage::Blob.find_signed(json["signed_id"]).metadata.dig("api_upload", "purpose")
  end

  test "un PDF d'atelier ne se rattache qu'à la publication, par le graphiste qui l'a réservé" do
    notebook = carnet_en_mise_en_forme
    CarnetTeamMember.assign!(@hub, :designer, [ @membre.id ])
    entrer
    signed_id = envoyer_un_pdf

    # Un autre usage : le même blob ne sert pas d'avatar.
    patch "/api/v1/my/profile", params: { avatar: signed_id }, as: :json, headers: ORIGINE
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", code

    # Un autre membre, même graphiste, ne peut pas réclamer le blob de celui-ci.
    third_party = membre!("noa.envoi@exemple.org", "Noa Envoi")
    CarnetTeamMember.assign!(@hub, :designer, [ @membre.id, third_party.id ])
    entrer(third_party)
    patch "/api/v1/my/notebooks/workshop/#{notebook.id}/publish", params: { pdf: signed_id }, as: :json, headers: ORIGINE
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", code
    assert_not notebook.reload.published?
  end

  test "la prise d'identité ne dépose aucun document de formation" do
    activity = activite_dont_il_forme
    get "/my/auth/verify", params: { token: MySemisto::Token.generate_impersonation_token(@membre) }
    post "/api/v1/my/activities/#{activity.id}/documents", params: { files: [ "x" ] }, as: :json, headers: ORIGINE
    assert_response :forbidden
    assert_equal "impersonation_refused", code
  end

  test "la prise d'identité ne réserve rien" do
    get "/my/auth/verify", params: { token: MySemisto::Token.generate_impersonation_token(@membre) }
    assert cookies[:my_semisto_impersonation].present?
    reserver
    assert_response :forbidden
    assert_equal "impersonation_refused", code
  end

  test "l'écriture exige la même origine" do
    entrer
    post "/api/v1/direct_uploads", as: :json,
         params: { filename: "a.png", byte_size: 10, checksum: "x", purpose: "member_avatar" }
    assert_response :forbidden
    assert_equal "cross_origin", code
  end

  test "la taille maximale est celle de l'équipe" do
    entrer
    reserver(byte_size: ApiDirectUpload::MAX_BYTES + 1)
    assert_response :unprocessable_content
    assert_equal "too_large", code
    assert_equal ApiDirectUpload::MAX_BYTES, json.dig("error", "max_bytes")
  end

  test "les réservations d'un membre sont limitées en cadence" do
    ApiDirectUpload::Cadence.backend = ActiveSupport::Cache::MemoryStore.new
    entrer
    ApiDirectUpload::MEMBER_RESERVATIONS_PER_WINDOW.times do
      reserver
      assert_response :created
    end
    reserver
    assert_response :too_many_requests
    assert_equal "rate_limited", code
    entrer(@autre)
    reserver
    assert_response :created, "la limite est par membre"
  end

  test "une session d'équipe réserve toujours comme avant, avec ou sans usage" do
    sign_in_as users(:one)
    post "/api/v1/direct_uploads", as: :json, headers: ORIGINE,
         params: { filename: "a.png", byte_size: PNG.bytesize, checksum: Digest::MD5.base64digest(PNG) }
    assert_response :created, response.body
    assert_equal users(:one).id, ActiveStorage::Blob.find_signed(json["signed_id"]).metadata.dig("api_upload", "user_id")
  end
end
