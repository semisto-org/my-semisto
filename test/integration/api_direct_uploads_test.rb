require "test_helper"

# 2026-10-22 — envoyer un justificatif par l'API sans multipart (Michael :
# « ajoute à l'API l'envoi de fichiers »). Réserver l'envoi, PUT les octets,
# passer le `signed_id` à la pièce.
class ApiDirectUploadsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    token = ApiToken.create!(user: @user, hub: @hub, name: "compta", scopes: %w[administratio])
    @auth = { "Authorization" => "Bearer #{token.raw_token}" }
    @bytes = file_fixture("document.pdf").binread
    @expense = @hub.expenses.create!(name: "Google Cloud", amount_excl_vat_euros: "3.39", vat_rate: "21",
                                     status: "paid", invoice_date: Date.new(2026, 7, 31))
  end

  def reserve!(bytes: @bytes, auth: @auth, filename: "5652553589.pdf")
    post "/api/v1/direct_uploads", as: :json, headers: auth,
         params: { filename: filename, byte_size: bytes.bytesize,
                   checksum: Digest::MD5.base64digest(bytes), content_type: "application/pdf" }
    assert_response :created, response.body
    response.parsed_body
  end

  def put_bytes!(reservation, bytes: @bytes)
    put reservation["upload_url"], params: bytes, headers: reservation["headers"]
    assert_response :no_content
  end

  test "réserver, envoyer les octets, puis joindre le justificatif à une dépense par son signed_id" do
    reservation = reserve!
    assert reservation["signed_id"].present?
    assert_includes reservation["curl"], "curl --fail -X PUT"
    put_bytes!(reservation)

    patch "/api/v1/administratio/expenses/#{@expense.id}", as: :json, headers: @auth,
          params: { documents: [ reservation["signed_id"] ] }
    assert_response :success, response.body
    assert_equal [ "5652553589.pdf" ], response.parsed_body.dig("expense", "documents").map { _1["filename"] }
    assert_not response.parsed_body.dig("expense", "justificatif_manquant")
    assert_equal @bytes, @expense.reload.documents.first.download
    assert FinanceAuditEvent.for_piece(@expense).where(action: "document_added").exists?, "l'ajout est journalisé"
  end

  test "une recette reçoit aussi ses justificatifs par signed_id, à la création" do
    reservation = reserve!
    put_bytes!(reservation)
    post "/api/v1/administratio/revenues", as: :json, headers: @auth,
         params: { name: "Vente", amount_excl_vat_cents: 1000, vat_rate: "21", status: "confirmed",
                   date: "2026-10-01", document: reservation["signed_id"] }
    assert_response :created, response.body
    assert_equal 1, @hub.revenues.find(response.parsed_body.dig("revenue", "id")).documents.count
  end

  test "un signed_id dont les octets ne sont pas arrivés est refusé, et la pièce n'est pas touchée" do
    reservation = reserve!
    patch "/api/v1/administratio/expenses/#{@expense.id}", as: :json, headers: @auth,
          params: { name: "Renommée", documents: [ reservation["signed_id"] ] }
    assert_response :unprocessable_content
    assert_equal "upload_incomplete", response.parsed_body.dig("error", "code")
    assert_equal "Google Cloud", @expense.reload.name
    assert_not @expense.documents.attached?
  end

  test "un signed_id qui n'a pas été réservé par cette personne pour ce hub ne s'attache à rien" do
    foreign = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(@bytes), filename: "ailleurs.pdf")
    patch "/api/v1/administratio/expenses/#{@expense.id}", as: :json, headers: @auth,
          params: { documents: [ foreign.signed_id ] }
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", response.parsed_body.dig("error", "code")

    other = users(:two)
    other.memberships.find_or_create_by!(hub: @hub)
    InterfaceGrant.find_or_create_by!(user: other, interface: "administratio", hub: @hub)
    other_token = ApiToken.create!(user: other, hub: @hub, name: "autre", scopes: %w[administratio])
    theirs = reserve!(auth: { "Authorization" => "Bearer #{other_token.raw_token}" })
    put_bytes!(theirs)
    patch "/api/v1/administratio/expenses/#{@expense.id}", as: :json, headers: @auth,
          params: { documents: [ theirs["signed_id"] ] }
    assert_equal "invalid_signed_id", response.parsed_body.dig("error", "code")

    patch "/api/v1/administratio/expenses/#{@expense.id}", as: :json, headers: @auth,
          params: { documents: [ "pas-un-signed-id" ] }
    assert_equal "invalid_signed_id", response.parsed_body.dig("error", "code")
    assert_not @expense.reload.documents.attached?
  end

  test "une réservation incomplète ou trop lourde est refusée par son code" do
    post "/api/v1/direct_uploads", as: :json, headers: @auth,
         params: { filename: "x.pdf", byte_size: 0, checksum: "abc" }
    assert_equal "invalid_upload", response.parsed_body.dig("error", "code")
    post "/api/v1/direct_uploads", as: :json, headers: @auth,
         params: { filename: "x.pdf", byte_size: ApiDirectUpload::MAX_BYTES + 1, checksum: "abc" }
    assert_equal "too_large", response.parsed_body.dig("error", "code")
    post "/api/v1/direct_uploads", as: :json, params: { filename: "x.pdf", byte_size: 3, checksum: "abc" }
    assert_response :unauthorized
  end

  test "un usage déclaré relève le plafond pour lui seul, et le fichier ne s'attache qu'à cet usage" do
    big = ApiDirectUpload::MAX_BYTES + 1
    post "/api/v1/direct_uploads", as: :json, headers: @auth,
         params: { filename: "cours.pdf", byte_size: big, checksum: "abc", purpose: "training_document" }
    assert_response :created, response.body
    post "/api/v1/direct_uploads", as: :json, headers: @auth,
         params: { filename: "cours.pdf", byte_size: TrainingDocument::MAX_FILE_BYTES + 1, checksum: "abc", purpose: "training_document" }
    assert_equal "too_large", response.parsed_body.dig("error", "code")
    assert_equal TrainingDocument::MAX_FILE_BYTES, response.parsed_body.dig("error", "max_bytes")
    post "/api/v1/direct_uploads", as: :json, headers: @auth,
         params: { filename: "x.pdf", byte_size: 3, checksum: "abc", purpose: "avatar_geant" }
    assert_equal "invalid_purpose", response.parsed_body.dig("error", "code")

    post "/api/v1/direct_uploads", as: :json, headers: @auth,
         params: { filename: "cours.pdf", byte_size: @bytes.bytesize, checksum: Digest::MD5.base64digest(@bytes),
                   content_type: "application/pdf", purpose: "training_document" }
    reservation = response.parsed_body
    put_bytes!(reservation)
    patch "/api/v1/administratio/expenses/#{@expense.id}", as: :json, headers: @auth,
          params: { documents: [ reservation["signed_id"] ] }
    assert_equal "invalid_signed_id", response.parsed_body.dig("error", "code"), "un document de formation ne devient pas un justificatif"
    assert_not @expense.reload.documents.attached?
    blob = ApiDirectUpload.blob_for!(reservation["signed_id"], user: @user, hub: @hub, purpose: "training_document")
    assert_equal "cours.pdf", blob.filename.to_s
  end

  test "le multipart d'avant continue de fonctionner" do
    patch "/api/v1/administratio/expenses/#{@expense.id}", headers: @auth,
          params: { document: fixture_file_upload("document.pdf", "application/pdf") }
    assert_response :success
    assert @expense.reload.documents.attached?
  end
end
