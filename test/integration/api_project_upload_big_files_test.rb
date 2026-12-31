require "test_helper"

# v2 : envoyer et remplacer un fichier de coffre de plus de 100 Mo depuis React.
# L'usage `project_upload` de `POST /api/v1/direct_uploads` porte le plafond de la
# v1 (`Upload::STANDALONE_MAX_BYTES`, 5 Go) et ne s'attache qu'à un `Upload`.
# Ce que ce banc gèle :
# - l'équipe réserve au-delà de 100 Mo, jusqu'à 5 Go, pas au-delà (422 too_large) ;
# - sans usage, 100 Mo restent la borne ;
# - la session du portail n'a pas cet usage (422 invalid_purpose) ;
# - un blob `project_upload` se dépose et remplace dans un coffre, mais ne devient ni
#   un justificatif ni une pièce d'un autre usage ; un blob d'un autre usage ou d'un
#   autre hub est refusé à l'attache. Personnes fictives.
class ApiProjectUploadBigFilesTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze
  PNG = File.binread(Rails.root.join("test/fixtures/files/avatar.png")).freeze
  USAGE = ApiDirectUpload::PROJECT_UPLOAD_PURPOSE
  # Le client dit le hub du projet (`X-Hub-Id`), comme `envoyerFichier({ hubId })`.
  def request_headers = ORIGIN.merge("X-Hub-Id" => @hub.id.to_s)

  setup do
    MySemisto::AuthThrottle.reset!
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def json = JSON.parse(response.body)
  def code = json.dig("error", "code")

  def projet(name)
    Current.set(user: @other_one, hub: @hub) do
      p = Project.create!(hub: @hub, name: name, kind: "circle", creator: @other_one, access: "invite_only")
      [ @other_one, @me ].each { |m| p.project_memberships.find_or_create_by!(user: m) }
      @vault = p.install_tool!(kind: "vault", creator: @other_one).root_recording
      p
    end
  end

  def fichier(project, name)
    Current.set(user: @other_one, hub: project.hub) do
      r = Recording.compose!(bucket: project, creator: @other_one, parent: @vault, recordable: Upload.new, title: name)
      r.recordable.file.attach(io: StringIO.new("plan"), filename: name, content_type: "application/pdf")
      r.recordable.save!
      r
    end
  end

  def book(size, purpose: USAGE, checksum: "abc")
    post "/api/v1/direct_uploads", as: :json, headers: request_headers,
         params: { filename: "chantier.mp4", byte_size: size, checksum: checksum, content_type: "video/mp4", purpose: purpose }.compact
  end

  # Un blob réellement envoyé (octets d'un PNG), réservé par `ApiDirectUpload.reserve!`.
  def send_out(purpose: USAGE)
    post "/api/v1/direct_uploads", as: :json, headers: request_headers,
         params: { filename: "plan.png", byte_size: PNG.bytesize, checksum: Digest::MD5.base64digest(PNG),
                   content_type: "image/png", purpose: purpose }.compact
    assert_response :created, response.body
    r = json
    put r["upload_url"], params: PNG, headers: r["headers"]
    assert_response :no_content
    r["signed_id"]
  end

  def base(p) = "/api/v1/my/projects/#{p.id}/uploads"

  test "l'équipe réserve au-delà de 100 Mo, jusqu'au plafond de la v1, pas au-delà" do
    sign_in_as @me
    book(ApiDirectUpload::MAX_BYTES + 1)
    assert_response :created, response.body
    book(Upload::STANDALONE_MAX_BYTES)
    assert_response :created, response.body
    blob = ActiveStorage::Blob.find_signed!(json["signed_id"])
    assert_equal USAGE, blob.metadata.dig(ApiDirectUpload::MARKER, "purpose")
    assert_equal @me.id, blob.metadata.dig(ApiDirectUpload::MARKER, "user_id")
    assert_equal @hub.id, blob.metadata.dig(ApiDirectUpload::MARKER, "hub_id")

    book(Upload::STANDALONE_MAX_BYTES + 1)
    assert_response :unprocessable_content
    assert_equal "too_large", code
    assert_equal Upload::STANDALONE_MAX_BYTES, json.dig("error", "max_bytes")
  end

  test "sans usage, une réservation de plus de 100 Mo reste refusée" do
    sign_in_as @me
    book(ApiDirectUpload::MAX_BYTES + 1, purpose: nil)
    assert_response :unprocessable_content
    assert_equal "too_large", code
  end

  test "la session du portail n'a pas cet usage : 422 invalid_purpose" do
    member = Member.create!(email: "camille.gros@exemple.org", name: "Camille Gros", locale: "fr", portal_enabled: true)
    MemberEnrollment.create!(member: member, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
    assert cookies[:my_semisto_session].present?

    book(ApiDirectUpload::MAX_BYTES + 1)
    assert_response :unprocessable_content
    assert_equal "invalid_purpose", code
    book(1024)
    assert_equal "invalid_purpose", code
  end

  test "un blob project_upload se dépose dans un coffre et remplace un fichier" do
    sign_in_as @me
    p = projet("Verger")
    f = fichier(p, "plan.pdf")

    post "#{base(p)}/#{f.id}/replace", params: { signed_id: send_out }, headers: ORIGIN, as: :json
    assert_response :success, response.body
    assert_equal 1, json.dig("project_upload", "versions").size
    assert_equal "plan.png", json.dig("project_upload", "fichier", "file", "filename")

    assert_difference -> { Recording.where(bucket: p, recordable_type: "Upload").count }, 1 do
      post base(p), params: { vault_id: @vault.id, signed_ids: [ send_out ] }, headers: ORIGIN, as: :json
    end
    assert_response :created, response.body
  end

  test "un blob d'un autre usage est refusé à l'attache d'un fichier de coffre" do
    sign_in_as @me
    p = projet("Verger")
    f = fichier(p, "plan.pdf")
    course = send_out(purpose: "training_document")

    post "#{base(p)}/#{f.id}/replace", params: { signed_id: course }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", code

    post base(p), params: { vault_id: @vault.id, signed_ids: [ course ] }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "no_file_added", code
    assert_equal "invalid_signed_id", json["failures"].first["code"]
  end

  test "un blob project_upload ne s'attache à aucune autre pièce" do
    sign_in_as @me
    signed = send_out
    blob = ApiDirectUpload.blob_for!(signed, user: @me, hub: @hub, purpose: USAGE)
    assert_equal "plan.png", blob.filename.to_s
    [ nil, "training_document", "expense_receipt" ].each do |other|
      error = assert_raises(ApiDirectUpload::Refused) { ApiDirectUpload.blob_for!(signed, user: @me, hub: @hub, purpose: other) }
      assert_equal "invalid_signed_id", error.code
    end
  end

  test "le blob d'une autre personne, ou d'un autre hub, est refusé" do
    sign_in_as @me
    p = projet("Verger")
    f = fichier(p, "plan.pdf")
    reserve = lambda do |by, hub|
      ActiveStorage::Blob.create_and_upload!(
        io: StringIO.new(PNG), filename: "x.png", content_type: "image/png",
        metadata: { ApiDirectUpload::MARKER => { "user_id" => by.id, "hub_id" => hub.id, "purpose" => USAGE } }
      ).signed_id
    end

    post "#{base(p)}/#{f.id}/replace", params: { signed_id: reserve.call(@me, hubs(:catalunya)) }, headers: ORIGIN, as: :json
    assert_equal "invalid_signed_id", code, "réservé pour un autre hub"
    post "#{base(p)}/#{f.id}/replace", params: { signed_id: reserve.call(@other_one, @hub) }, headers: ORIGIN, as: :json
    assert_equal "invalid_signed_id", code, "réservé par une autre personne"
    assert_equal "plan.pdf", f.recordable.reload.file.filename.to_s
  end
end
