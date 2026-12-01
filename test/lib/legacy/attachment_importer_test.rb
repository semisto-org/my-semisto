require "test_helper"

# C1 — Legacy::AttachmentImporter : ré-attachement des binaires depuis l'archive
# disque legacy. Connexion legacy doublée + storage factice sous tmp/.
class LegacyAttachmentImporterTest < ActiveSupport::TestCase
  FakeConnection = Struct.new(:rows) do
    def select_all(_sql) = rows.map(&:stringify_keys)
  end

  setup do
    @hub = hubs(:wallonie)
    @root = Rails.root.join("tmp", "legacy_storage_test", SecureRandom.hex(4))
    @expense = Expense.create!(hub: @hub, name: "Broyeur", amount_excl_vat_cents: 10_000, vat_rate: "21")
    LegacyRef.link!("expenses", 77, @expense)
  end

  # Seulement NOTRE racine : le répertoire parent est partagé avec le test du
  # volet 2 et les process parallèles (rm_rf global = pollution inter-process).
  teardown { FileUtils.rm_rf(@root) }

  # Écrit un fichier au layout disque ActiveStorage (ab/cd/clé) et retourne la ligne legacy.
  def blob_row(key:, content: "contenu-facture", **overrides)
    dir = @root.join(key[0, 2], key[2, 2])
    FileUtils.mkdir_p(dir)
    File.write(dir.join(key), content)
    { id: 501, record_type: "Expense", record_id: 77, name: "document",
      key: key, filename: "facture.pdf", content_type: "application/pdf",
      checksum: OpenSSL::Digest::MD5.base64digest(content), byte_size: content.bytesize }.merge(overrides)
  end

  def importer_for(rows)
    Legacy::AttachmentImporter.new(storage_root: @root, connection: FakeConnection.new(rows))
  end

  test "attache le fichier à la cible, checksum vérifié, LegacyRef posé" do
    summary = importer_for([ blob_row(key: "abcd1234efgh") ]).run

    assert_equal 1, summary[:attached]
    assert_empty summary[:checksum_mismatches]
    assert @expense.reload.document.attached?
    assert_equal "facture.pdf", @expense.document.filename.to_s
    assert_equal "contenu-facture", @expense.document.download
    assert LegacyRef.for("active_storage_attachments", 501)
  end

  test "rejeu ×2 = zéro doublon (unchanged, pas de re-attach)" do
    importer_for([ blob_row(key: "abcd1234efgh") ]).run
    summary = importer_for([ blob_row(key: "abcd1234efgh") ]).run
    assert_equal({ attached: 0, unchanged: 1 }, summary.slice(:attached, :unchanged))
  end

  test "fichier absent de l'archive → listé, jamais silencieux" do
    row = { id: 502, record_type: "Expense", record_id: 77, name: "document",
            key: "zzzz9999yyyy", filename: "perdu.pdf", content_type: "application/pdf",
            checksum: "x", byte_size: 1 }
    summary = importer_for([ row ]).run
    assert_equal 0, summary[:attached]
    assert_equal [ 502 ], summary[:missing_files].map { |m| m[:attachment_id] }
  end

  test "cible pas encore importée → différé, rejouable" do
    summary = importer_for([ blob_row(key: "abcd1234efgh", record_id: 999) ]).run
    assert_equal 1, summary[:deferred]
    assert_equal 0, summary[:attached]
  end

  # #389 — une dépense porte désormais PLUSIEURS justificatifs : un fichier déjà
  # attaché n'est toujours jamais REMPLACÉ, mais la pièce legacy vient s'ajouter
  # à côté au lieu d'être écartée (c'était une limite du mono-attachement).
  test "un fichier déjà attaché n'est jamais remplacé : la pièce legacy s'ajoute" do
    @expense.documents.attach(io: StringIO.new("déjà-là"), filename: "existant.pdf")
    summary = importer_for([ blob_row(key: "abcd1234efgh") ]).run
    assert_equal 0, summary[:extra_skipped]
    assert_equal 1, summary[:attached]
    filenames = @expense.reload.documents.attachments.map { |a| a.filename.to_s }
    assert_includes filenames, "existant.pdf"
    assert_equal 2, filenames.size
  end

  test "types hors périmètre comptés, pas importés" do
    row = { id: 600, record_type: "NotionAsset", record_id: 1, name: "file",
            key: "abcd1234efgh", filename: "x", content_type: "image/png", checksum: "x", byte_size: 1 }
    summary = importer_for([ row ]).run
    assert_equal({ "NotionAsset.file" => 1 }, summary[:out_of_scope])
  end

  test "types document (volet 2) comptés sous upload_scope, pas importés ici" do
    row = { id: 601, record_type: "GuildDocument", record_id: 1, name: "file",
            key: "abcd1234efgh", filename: "x", content_type: "application/pdf", checksum: "x", byte_size: 1 }
    summary = importer_for([ row ]).run
    assert_equal({ "GuildDocument.file" => 1 }, summary[:upload_scope])
    assert_empty summary[:out_of_scope]
  end

  # --- M.1b : avatar de contact → Member#avatar_image (via LegacyRef contact_profiles) ---

  test "Contact.avatar_image → Member#avatar_image, résolu via LegacyRef contact_profiles" do
    member = Member.create!(email: "lea@example.org", name: "Léa", locale: "fr")
    LegacyRef.link!("contact_profiles", 88, member) # posé par ContactProfileImporter
    row = blob_row(id: 700, record_type: "Contact", record_id: 88, name: "avatar_image",
                   filename: "lea.png", content_type: "image/png", key: "avatarkey123",
                   content: "png-bytes-lea")

    summary = importer_for([ row ]).run

    assert_equal 1, summary[:attached]
    assert_empty summary[:checksum_mismatches]
    assert member.reload.avatar_image.attached?
    assert_equal "lea.png", member.avatar_image.filename.to_s
    assert_equal "png-bytes-lea", member.avatar_image.download
    assert LegacyRef.for("active_storage_attachments", 700)
  end

  test "Contact.avatar_image sans Member résolu → différé, rejouable" do
    row = blob_row(id: 701, record_type: "Contact", record_id: 999, name: "avatar_image",
                   filename: "x.png", content_type: "image/png", key: "avatarkey456")
    summary = importer_for([ row ]).run
    assert_equal 1, summary[:deferred]
    assert_equal 0, summary[:attached]
  end

  # --- M.1b : fichier de document de formation → TrainingDocument#file (recordable) ---

  test "Academy::TrainingDocument.file → TrainingDocument#file (recordable), via academy_training_documents" do
    creator = users(:one)
    project = Project.create!(hub: @hub, creator: creator, name: "CFC", kind: "academy")
    document = Recording.compose!(bucket: project, creator: creator,
                                  recordable: TrainingDocument.new(name: "Support", uploaded_by: "team", uploaded_at: Time.current),
                                  title: "Support").recordable
    LegacyRef.link!("academy_training_documents", 5, document) # posé par TrainingDocumentImporter
    row = blob_row(id: 702, record_type: "Academy::TrainingDocument", record_id: 5, name: "file",
                   filename: "support.pdf", content_type: "application/pdf", key: "tdockey1234",
                   content: "contenu-support")

    summary = importer_for([ row ]).run

    assert_equal 1, summary[:attached]
    assert_empty summary[:checksum_mismatches]
    assert document.reload.file.attached?
    assert_equal "support.pdf", document.file.filename.to_s
    assert_equal "contenu-support", document.file.download
    assert LegacyRef.for("active_storage_attachments", 702)
    assert_empty summary[:upload_scope] # plus dans le volet 2
  end
end
