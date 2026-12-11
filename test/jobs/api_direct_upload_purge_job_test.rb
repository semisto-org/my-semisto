require "test_helper"

# Le nettoyage des envois directs jamais rattachés (`ApiDirectUploadPurgeJob`) :
# seuls les blobs réservés par l'API (marqueur `api_upload`), sans pièce, et plus
# vieux que `ApiDirectUpload::UNATTACHED_RETENTION` partent. Un blob récent, un blob
# rattaché et un blob d'ailleurs (sans marqueur) restent.
class ApiDirectUploadPurgeJobTest < ActiveJob::TestCase
  PNG = File.binread(Rails.root.join("test/fixtures/files/avatar.png")).freeze

  setup do
    @hub = hubs(:wallonie)
    @membre = Member.create!(email: "camille.nettoyage@exemple.org", name: "Camille Nettoyage", locale: "fr", portal_enabled: true)
  end

  def reserver!(age:)
    blob = ApiDirectUpload.reserve!(member: @membre, hub: @hub, filename: "a.png", byte_size: PNG.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(PNG), content_type: "image/png", purpose: "member_avatar")
    blob.upload(StringIO.new(PNG))
    blob.update_columns(created_at: age.ago)
    blob
  end

  test "un envoi réservé et jamais rattaché disparaît après la rétention, octets compris" do
    vieux = reserver!(age: ApiDirectUpload::UNATTACHED_RETENTION + 1.hour)
    cle = vieux.key
    assert_difference -> { ActiveStorage::Blob.count }, -1 do
      ApiDirectUploadPurgeJob.perform_now
    end
    assert_nil ActiveStorage::Blob.find_by(id: vieux.id)
    assert_not ActiveStorage::Blob.service.exist?(cle)
  end

  test "un envoi récent, un envoi rattaché et un blob sans marqueur restent" do
    recent = reserver!(age: 1.hour)
    rattache = reserver!(age: ApiDirectUpload::UNATTACHED_RETENTION + 1.day)
    @membre.avatar_image.attach(rattache)
    ailleurs = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(PNG), filename: "b.png", content_type: "image/png")
    ailleurs.update_columns(created_at: 30.days.ago)

    assert_no_difference -> { ActiveStorage::Blob.count } do
      ApiDirectUploadPurgeJob.perform_now
    end
    [ recent, rattache, ailleurs ].each { |b| assert ActiveStorage::Blob.exists?(b.id) }
  end

  # ── Les justificatifs comptables gardés exprès (revue PR #329) ─────────────

  def depense_avec_justificatif!
    depense = @hub.expenses.create!(name: "Facture fournisseur", amount_excl_vat_euros: "100", vat_rate: "21", status: "paid")
    blob = reserver!(age: ApiDirectUpload::UNATTACHED_RETENTION + 1.day)
    depense.documents.attach(blob)
    [ depense, blob ]
  end

  def journal_rend?(depense, blob, action)
    event = depense.journal_events.where(action: action).last
    FinanceJournalHelperProbe.new.journal_documents(event).any? { |_nom, b| b&.id == blob.id }
  end

  class FinanceJournalHelperProbe
    include FinanceJournalHelper
  end

  test "le justificatif réservé par l'API, détaché par remove_document!, survit au nettoyage et se relit au journal" do
    depense, blob = depense_avec_justificatif!
    assert blob.reload.metadata.dig(ApiDirectUpload::MARKER, "attached")
    depense.remove_document!(depense.documents.attachments.first.id)

    ApiDirectUploadPurgeJob.perform_now

    assert ActiveStorage::Blob.exists?(blob.id)
    assert journal_rend?(depense, blob, "document_removed")
  end

  test "le justificatif d'une dépense supprimée survit au nettoyage et se relit au journal" do
    depense, blob = depense_avec_justificatif!
    depense.deletion_reason = "Doublon" # pièce numérotée : un motif est exigé
    depense.destroy!

    ApiDirectUploadPurgeJob.perform_now

    assert ActiveStorage::Blob.exists?(blob.id)
    assert journal_rend?(depense, blob, "deleted")
  end

  test "un blob cité par le journal reste même sans la marque d'attache" do
    depense, blob = depense_avec_justificatif!
    depense.remove_document!(depense.documents.attachments.first.id)
    meta = blob.reload.metadata
    blob.update_columns(metadata: meta.merge(ApiDirectUpload::MARKER => meta[ApiDirectUpload::MARKER].except("attached")))

    ApiDirectUploadPurgeJob.perform_now

    assert ActiveStorage::Blob.exists?(blob.id)
  end

  test "un blob natif dont « api_upload » n'est pas la clé de premier niveau n'est pas purgé" do
    [ { "x" => "api_upload" }, { "custom" => { "api_upload" => { "member_id" => 1 } } } ].each do |metadata|
      blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(PNG), filename: "c.png", content_type: "image/png")
      blob.update_columns(created_at: 30.days.ago, metadata: metadata)

      ApiDirectUploadPurgeJob.perform_now

      assert ActiveStorage::Blob.exists?(blob.id), "metadata #{metadata.inspect} ne doit pas être purgé"
    end
  end

  test "un blob réservé, jamais rattaché et vieux est purgé" do
    vieux = reserver!(age: ApiDirectUpload::UNATTACHED_RETENTION + 1.day)
    assert_not vieux.metadata.dig(ApiDirectUpload::MARKER, "attached")
    ApiDirectUploadPurgeJob.perform_now
    assert_nil ActiveStorage::Blob.find_by(id: vieux.id)
  end
end
