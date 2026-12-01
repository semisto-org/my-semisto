require "test_helper"

# C1 volet 2 — Legacy::UploadFilesImporter : les binaires legacy de type
# « document » deviennent des Upload de la spine, dans le bon vault/dossier.
# Connexion legacy doublée (tables keyées par nom) + storage factice sous tmp/,
# comme le test du volet 1 (LegacyAttachmentImporterTest).
class LegacyUploadFilesImporterTest < ActiveSupport::TestCase
  LEGACY_CREATED = Time.zone.parse("2025-03-10 11:34:19")
  LEGACY_UPDATED = Time.zone.parse("2025-03-17 09:02:59")
  LEGACY_DELETED = Time.zone.parse("2025-03-20 08:00:00")

  # Double de la connexion legacy : sert la table nommée dans le FROM.
  FakeConnection = Struct.new(:tables) do
    def select_all(sql)
      Array(tables[sql[/FROM (\w+)/, 1]]).map(&:stringify_keys)
    end
  end

  setup do
    @hub = hubs(:wallonie)
    @creator = users(:one)
    @root = Rails.root.join("tmp", "legacy_storage_test", SecureRandom.hex(4))
  end

  # Seulement NOTRE racine : le répertoire parent est partagé avec le test du
  # volet 1 et les process parallèles (rm_rf global = pollution inter-process).
  teardown { FileUtils.rm_rf(@root) }

  def importer_for(tables)
    Legacy::UploadFilesImporter.new(hub: @hub, creator: @creator,
                                    storage_root: @root, connection: FakeConnection.new(tables))
  end

  # Écrit un fichier au layout disque ActiveStorage (ab/cd/clé) et retourne la
  # ligne pré-jointe attachment+blob telle que la lit l'importeur.
  def att_row(id:, record_type:, record_id:, key:, content: "contenu-#{key}", filename: "doc.pdf", **overrides)
    dir = @root.join(key[0, 2], key[2, 2])
    FileUtils.mkdir_p(dir)
    File.write(dir.join(key), content)
    { id: id, record_type: record_type, record_id: record_id, name: "file", created_at: LEGACY_CREATED,
      key: key, filename: filename, content_type: "application/pdf",
      checksum: OpenSSL::Digest::MD5.base64digest(content), byte_size: content.bytesize }.merge(overrides)
  end

  def academy_project!(legacy_id: 30, vault: false)
    project = Project.create!(hub: @hub, creator: @creator, name: "CFC 2025-2026", kind: "academy")
    project.install_tool!(kind: "vault", creator: @creator) if vault
    LegacyRef.link!("academy_trainings", legacy_id, project)
    project
  end

  def vault_root(project) = project.tools.find_by(kind: "vault").root_recording

  def upload_for(attachment_id) = LegacyRef.for("active_storage_attachments", attachment_id).new_record

  # --- Invariants génériques du volet, sur PoleProject (cible simple, sans ligne
  # document intermédiaire). Academy::TrainingDocument a QUITTÉ le volet 2 (M.1b) :
  # son binaire s'attache désormais sur le recordable TrainingDocument via le
  # volet 1 (Legacy::AttachmentImporter, DIRECT_TARGETS). --------------------

  def pole_project!(legacy_id: 33)
    project = Project.create!(hub: @hub, creator: @creator, name: "Syllabus", kind: "circle")
    LegacyRef.link!("pole_projects", legacy_id, project)
    project
  end

  def pole_tables(id:, key:, **overrides)
    { "active_storage_attachments" => [ att_row(id: id, record_type: "PoleProject", record_id: 33, key: key, **overrides) ] }
  end

  test "rejeu ×2 = zéro doublon (unchanged, aucune écriture)" do
    pole_project!
    tables = pole_tables(id: 1662, key: "polekey12345")
    importer_for(tables).run

    assert_no_difference [ "Upload.count", "Recording.count", "ActiveStorage::Attachment.count" ] do
      summary = importer_for(tables).run
      assert_equal({ created: 0, unchanged: 1 }, summary.slice(:created, :unchanged))
    end
  end

  test "checksum legacy ≠ nouveau blob → divergence listée (gate binaire)" do
    pole_project!
    tables = pole_tables(id: 1662, key: "polekey12345", checksum: "pas-le-bon==")

    summary = importer_for(tables).run

    assert_equal 1, summary[:created]
    assert_equal [ 1662 ], summary[:checksum_mismatches].map { |m| m[:attachment_id] }
  end

  test "fichier absent de l'archive → listé, aucune écriture (ni Upload ni vault)" do
    pole_project!
    row = { id: 1663, record_type: "PoleProject", record_id: 33, name: "file",
            created_at: LEGACY_CREATED, key: "zzzz9999yyyy", filename: "perdu.pdf",
            content_type: "application/pdf", checksum: "x", byte_size: 1 }
    tables = { "active_storage_attachments" => [ row ] }

    assert_no_difference [ "Recording.count", "Upload.count" ] do
      summary = importer_for(tables).run
      assert_equal [ 1663 ], summary[:missing_files].map { |m| m[:attachment_id] }
      assert_equal 0, summary[:created]
    end
  end

  test "cible pas encore importée → différé, puis créé au rejeu (healing)" do
    tables = pole_tables(id: 1662, key: "polekey12345")

    summary = importer_for(tables).run
    assert_equal({ created: 0, deferred: 1 }, summary.slice(:created, :deferred))
    assert_nil LegacyRef.for("active_storage_attachments", 1662)

    pole_project!
    summary = importer_for(tables).run
    assert_equal({ created: 1, deferred: 0 }, summary.slice(:created, :deferred))
  end

  # --- GuildDocument (coexistence avec le Document-métadonnées) -------------

  test "guild : Upload dans le vault du cercle, à côté du Document-métadonnées intact" do
    project = Project.create!(hub: @hub, creator: @creator, name: "Cercle finances", kind: "circle")
    LegacyRef.link!("guilds", 2, project)
    vault = project.install_tool!(kind: "vault", creator: @creator).root_recording
    metadata = Recording.compose!(bucket: project, creator: @creator, parent: vault,
                                  recordable: Document.new(body: "<p>méta</p>"),
                                  title: "Semisto ASBL - Budget 2025")
    LegacyRef.link!("guild_documents", 1, metadata.recordable)

    tables = {
      "active_storage_attachments" => [ att_row(id: 1683, record_type: "GuildDocument",
                                                record_id: 1, key: "guildkey1234", filename: "budget.pdf") ],
      "guild_documents" => [ { id: 1, guild_id: 2, name: "Semisto ASBL - Budget 2025", tags: [],
                               uploaded_by_id: nil, created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED } ]
    }

    summary = importer_for(tables).run

    assert_equal 1, summary[:created]
    upload = upload_for(1683)
    assert_equal vault, upload.recording.parent
    assert_equal "Semisto ASBL - Budget 2025", upload.recording.title
    # Coexistence : la ref "guild_documents" pointe toujours le Document-métadonnées.
    assert_equal metadata.recordable, LegacyRef.for("guild_documents", 1).new_record
    assert_equal %w[Document Upload], vault.children.order(:id).map(&:recordable_type)
  end

  # --- Design::ProjectDocument (soft-delete + orphelin) ----------------------

  test "design : vault du projet ; soft-deleted → corbeille ; orphelin project_id NULL → erreur listée" do
    project = Project.create!(hub: @hub, creator: @creator, name: "Vent de Terre", kind: "design")
    LegacyRef.link!("design_projects", 34, project)
    tables = {
      "active_storage_attachments" => [
        att_row(id: 1743, record_type: "Design::ProjectDocument", record_id: 42, key: "designkey123", filename: "plan.pdf"),
        att_row(id: 1746, record_type: "Design::ProjectDocument", record_id: 99, key: "designkey456", filename: "orphelin.pdf")
      ],
      "design_project_documents" => [
        { id: 42, project_id: 34, name: "Plan des plantations",
          created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED, deleted_at: LEGACY_DELETED },
        { id: 99, project_id: nil, name: "Orphelin Notion",
          created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED, deleted_at: nil }
      ]
    }

    summary = importer_for(tables).run

    assert_equal({ created: 1, trashed: 1, deferred: 0 }, summary.slice(:created, :trashed, :deferred))
    assert_equal 1, summary[:errors].size
    assert_match(/orphelin/, summary[:errors].first[:error])
    upload = upload_for(1743)
    assert_equal "trashed", upload.recording.status
    assert_equal "Plan des plantations", upload.recording.title
    assert_equal vault_root(project), upload.recording.parent
  end

  # --- PoleProject (pas de ligne document intermédiaire) ---------------------

  test "pole_project : titre = filename du blob, timestamps = attachment legacy" do
    project = Project.create!(hub: @hub, creator: @creator, name: "Syllabus du cursus", kind: "circle")
    LegacyRef.link!("pole_projects", 33, project)
    tables = { "active_storage_attachments" => [ att_row(id: 1650, record_type: "PoleProject",
                                                         record_id: 33, key: "polekey12345", filename: "syllabus.pdf") ] }

    summary = importer_for(tables).run

    assert_equal 1, summary[:created]
    upload = upload_for(1650)
    assert_equal "syllabus.pdf", upload.recording.title
    assert_equal vault_root(project), upload.recording.parent
    assert_equal LEGACY_CREATED, upload.created_at
  end

  # --- AlbumMediaItem (dossier-album, repli porteur) --------------------------

  test "album : Upload dans le dossier-album créé par le structurel" do
    project = academy_project!(vault: true)
    folder = Recording.compose!(bucket: project, creator: @creator, parent: vault_root(project),
                                recordable: Vault.new, title: "Album photos")
    LegacyRef.link!("albums", 3, folder.recordable)
    tables = {
      "active_storage_attachments" => [ att_row(id: 1710, record_type: "AlbumMediaItem",
                                                record_id: 1, key: "albumkey1234", filename: "photo.jpg") ],
      "album_media_items" => [ { id: 1, album_id: 3, caption: "Chantier de plantation",
                                 created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED, deleted_at: nil } ]
    }

    summary = importer_for(tables).run

    assert_equal 1, summary[:created]
    upload = upload_for(1710)
    assert_equal folder, upload.recording.parent
    assert_equal "Chantier de plantation", upload.recording.title
  end

  test "album non importé → repli au vault racine du porteur, noté dans fallbacks" do
    project = academy_project!(vault: true)
    tables = {
      "active_storage_attachments" => [ att_row(id: 1711, record_type: "AlbumMediaItem",
                                                record_id: 2, key: "albumkey5678", filename: "photo2.jpg") ],
      "album_media_items" => [ { id: 2, album_id: 3, caption: nil,
                                 created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED, deleted_at: nil } ],
      "albums" => [ { id: 3, albumable_type: "Academy::Training", albumable_id: 30, title: "Album" } ]
    }

    summary = importer_for(tables).run

    assert_equal 1, summary[:created]
    assert_equal [ 1711 ], summary[:fallbacks].map { |f| f[:attachment_id] }
    upload = upload_for(1711)
    assert_equal vault_root(project), upload.recording.parent
    assert_equal "photo2.jpg", upload.recording.title # caption vide → filename
  end

  # --- Strategy::Deliberation --------------------------------------------------

  test "délibération : Upload à côté du Document de la délibération (dossier Délibérations)" do
    project = Project.create!(hub: @hub, creator: @creator, name: "Stratégie (archive)", kind: "circle")
    project.install_tool!(kind: "vault", creator: @creator)
    folder = Recording.compose!(bucket: project, creator: @creator, parent: vault_root(project),
                                recordable: Vault.new, title: "Délibérations")
    doc = Recording.compose!(bucket: project, creator: @creator, parent: folder,
                             recordable: Document.new(body: "<p>délib</p>"), title: "Délibération 19")
    LegacyRef.link!("strategy_deliberations", 19, doc.recordable)
    tables = { "active_storage_attachments" => [ att_row(id: 1718, record_type: "Strategy::Deliberation",
                                                         record_id: 19, key: "delibkey1234", filename: "annexe.pdf") ] }

    summary = importer_for(tables).run

    assert_equal 1, summary[:created]
    upload = upload_for(1718)
    assert_equal folder, upload.recording.parent
    assert_equal "annexe.pdf", upload.recording.title
  end
end
