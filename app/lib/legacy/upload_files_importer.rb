module Legacy
  # C1 volet 2 (plan §3bis) — les binaires legacy de type « document » deviennent
  # des `Upload` de la SPINE (Recording.compose!), fichiers relus depuis
  # LEGACY_STORAGE_ROOT (layout ab/cd/clé). Classe SŒUR d'AttachmentImporter
  # (volet 1 : la cible EXISTE et porte l'attachment) — ici la cible n'existe
  # pas : chaque binaire devient un Upload composé dans le bon vault/dossier.
  # Mêmes conventions que le volet 1 : gate checksum MD5, #missing_files listés,
  # idempotence par LegacyRef namespacé "active_storage_attachments".
  #
  # Familles couvertes et destinations :
  #
  #   Academy::TrainingDocument.file (59) — N'EST PLUS ICI (M.1b). Le gap « pas
  #     d'enregistrement cible » est refermé : Legacy::Academy::TrainingDocument-
  #     Importer (Phase 9.4) crée un recordable TrainingDocument par ligne, et le
  #     binaire s'attache directement dessus via Legacy::AttachmentImporter (volet 1,
  #     DIRECT_TARGETS["Academy::TrainingDocument","file"]). Le dédoubler en Upload
  #     ici re-pointerait le LegacyRef "academy_training_documents" (posé par cet
  #     importeur) et laisserait le recordable sans fichier → retiré de RECORD_TYPES.
  #
  #   GuildDocument.file (6) → Upload dans le vault du projet-cercle (ligne
  #     guild_documents → guild_id → LegacyRef "guilds"). COEXISTENCE assumée :
  #     le structurel a déjà importé un Document-métadonnées par guild_document
  #     (LegacyRef "guild_documents" → Document, NON touché) — l'Upload vit à
  #     côté, même vault, même titre.
  #
  #   Design::ProjectDocument.file (6) → Upload dans le vault du projet design
  #     (ligne design_project_documents → project_id → LegacyRef
  #     "design_projects"). Même coexistence (5 Documents-métadonnées Conceptio ;
  #     la 6ᵉ ligne, #42, est soft-deleted → exclue du structurel, son binaire
  #     arrive ici à la corbeille). project_id NULL (orphelin Notion) → erreur
  #     listée, jamais silencieuse (aucun cas au snapshot).
  #
  #   PoleProject.project_documents (5) → Upload dans le vault du projet
  #     (LegacyRef "pole_projects") ; pas de ligne document intermédiaire →
  #     titre = filename du blob, timestamps = created_at de l'attachment legacy.
  #
  #   AlbumMediaItem.file (2) → Upload dans le DOSSIER d'album (LegacyRef
  #     "albums" → Vault enfant) ; album pas importé → repli au vault racine du
  #     projet porteur (noté #fallbacks), porteur irrésolu → différé. Coexiste
  #     avec le Document-métadonnées du structurel (LegacyRef "album_media_items").
  #
  #   Strategy::Deliberation.attachments (1) → Upload à côté du Document de la
  #     délibération (LegacyRef "strategy_deliberations" → son dossier
  #     « Délibérations », dans le vault du projet « Stratégie (archive) »).
  #
  # Lignes legacy soft-deleted (deleted_at — 4 academy + 1 design) : l'Upload
  # est créé PUIS sa Recording passe à la corbeille (status trashed, trashed_at
  # legacy) — zéro perte du binaire, zéro résurrection de contenu supprimé
  # (fidélité M5 ; aucune purge automatique de corbeille dans l'app).
  #
  # Invariants : idempotence stricte (rejeu ×2 = zéro doublon, LegacyRef
  # "active_storage_attachments" id → Upload) ; gate MD5 (checksum du nouveau
  # blob = checksum legacy, sinon #checksum_mismatches) ; fichier absent de
  # l'archive → #missing_files (AVANT toute écriture — jamais d'Upload vide) ;
  # cible non importée → #deferred (rejouable, le propre de l'étrangleur) ;
  # écriture via modèles/spine uniquement (compose! + attach), jamais de SQL brut.
  class UploadFilesImporter
    RECORD_TYPES = %w[GuildDocument Design::ProjectDocument
                      PoleProject AlbumMediaItem Strategy::Deliberation].freeze

    attr_reader :created, :unchanged, :deferred, :trashed,
                :missing_files, :checksum_mismatches, :fallbacks, :errors

    def initialize(hub:, creator:, storage_root: ENV.fetch("LEGACY_STORAGE_ROOT"),
                   connection: PlantExtractor.legacy_connection)
      @hub = hub
      @creator = creator
      @storage_root = Pathname(storage_root)
      @connection = connection
      @created = 0
      @unchanged = 0
      @deferred = 0
      @trashed = 0
      @missing_files = []
      @checksum_mismatches = []
      @fallbacks = []
      @errors = []
    end

    def run
      rows.each do |row|
        import_row(row)
      rescue ActiveRecord::ActiveRecordError, KeyError, IOError, SystemCallError => e
        @errors << { attachment_id: row[:id], error: "#{e.class}: #{e.message.to_s.truncate(160)}" }
        Rails.logger.warn("[Legacy::UploadFilesImporter] SKIP attachment##{row[:id]} — #{e.class}: #{e.message}")
      end
      Rails.logger.info("[Legacy::UploadFilesImporter] #{summary}")
      summary
    end

    def summary
      {
        created: created, unchanged: unchanged, deferred: deferred, trashed: trashed,
        missing_files: missing_files, checksum_mismatches: checksum_mismatches,
        fallbacks: fallbacks, errors: errors
      }
    end

    private

    attr_reader :hub, :creator

    def rows
      @connection.select_all(<<~SQL).to_a.map(&:symbolize_keys)
        SELECT a.id, a.record_type, a.record_id, a.name, a.created_at,
               b.key, b.filename, b.content_type, b.checksum, b.byte_size
        FROM active_storage_attachments a
        JOIN active_storage_blobs b ON b.id = a.blob_id
        WHERE a.record_type IN (#{RECORD_TYPES.map { |t| "'#{t}'" }.join(", ")})
        ORDER BY a.record_type, a.id
      SQL
    end

    def import_row(row)
      if LegacyRef.for("active_storage_attachments", row[:id])
        @unchanged += 1
        return
      end

      # Layout disque ActiveStorage : <racine>/ab/cd/abcd… (2 niveaux de 2 chars).
      # Vérifié AVANT la résolution de destination : un fichier absent est
      # terminal (listé), et la résolution peut installer un vault (effet de
      # bord inutile pour une ligne qui ne s'importera pas).
      path = @storage_root.join(row[:key][0, 2], row[:key][2, 2], row[:key])
      unless path.file?
        @missing_files << { attachment_id: row[:id], key: row[:key], filename: row[:filename] }
        return
      end

      dest = destination_for(row)
      if dest.nil?
        @deferred += 1 # cible pas (encore) importée — rejouable (étrangleur)
        return
      end

      recording = Recording.compose!(
        bucket: dest[:parent].bucket, creator: creator, parent: dest[:parent],
        recordable: Upload.new(created_at: dest[:created_at], updated_at: dest[:updated_at]),
        title: dest[:title].presence || row[:filename].to_s
      )
      upload = recording.recordable
      File.open(path, "rb") do |io|
        upload.file.attach(io: io, filename: row[:filename].to_s, content_type: row[:content_type].presence)
      end
      if upload.file.blob.checksum != row[:checksum]
        @checksum_mismatches << { attachment_id: row[:id], filename: row[:filename] }
      end
      if dest[:deleted_at].present?
        recording.update!(status: "trashed", trashed_at: dest[:deleted_at])
        @trashed += 1
      end
      LegacyRef.link!("active_storage_attachments", row[:id], upload)
      LegacyRef.link!(dest[:also_ref][0], dest[:also_ref][1], upload) if dest[:also_ref]
      @created += 1
    end

    # Destination (parent + titre + timestamps) d'un binaire, ou nil = différé.
    def destination_for(row)
      case row[:record_type]
      when "GuildDocument"             then guild_destination(row)
      when "Design::ProjectDocument"   then design_destination(row)
      when "PoleProject"               then pole_project_destination(row)
      when "AlbumMediaItem"            then album_destination(row)
      when "Strategy::Deliberation"    then deliberation_destination(row)
      end
    end

    def guild_destination(row)
      doc = side_row!("guild_documents", row[:record_id])
      project = new_record("guilds", doc[:guild_id]) or return nil
      { parent: vault_root!(project), title: doc[:name],
        created_at: doc[:created_at], updated_at: doc[:updated_at] }
    end

    def design_destination(row)
      doc = side_row!("design_project_documents", row[:record_id])
      if doc[:project_id].blank? # orphelin Notion — aucune destination possible, jamais silencieux
        raise KeyError, "design_project_documents##{doc[:id]} orphelin (project_id NULL) — archive Notion (Phase 11)"
      end
      project = new_record("design_projects", doc[:project_id]) or return nil
      { parent: vault_root!(project), title: doc[:name],
        created_at: doc[:created_at], updated_at: doc[:updated_at], deleted_at: doc[:deleted_at] }
    end

    def pole_project_destination(row)
      project = new_record("pole_projects", row[:record_id]) or return nil
      { parent: vault_root!(project), title: row[:filename].to_s,
        created_at: row[:created_at], updated_at: row[:created_at] }
    end

    def album_destination(row)
      item = side_row!("album_media_items", row[:record_id])
      if (album = new_record("albums", item[:album_id]))
        parent = album.recording # dossier-album créé par le structurel
      elsif (project = album_fallback_project(item))
        parent = vault_root!(project)
        @fallbacks << { attachment_id: row[:id],
                        note: "album ##{item[:album_id]} non importé — déposé au vault racine du porteur" }
      else
        return nil
      end
      { parent: parent, title: item[:caption].presence || row[:filename].to_s,
        created_at: item[:created_at], updated_at: item[:updated_at], deleted_at: item[:deleted_at] }
    end

    # Repli album : la ligne albums legacy donne le porteur (Guild / PoleProject /
    # Academy::Training / Design::Project → Project via LegacyRef), NULL → HQ.
    def album_fallback_project(item)
      album = side_rows("albums")[item[:album_id]] or return nil
      return hub.hq_project if album[:albumable_type].blank?
      table = Structurel::BaseImporter::PORTEUR_TABLES[album[:albumable_type].to_s] or return nil
      new_record(table, album[:albumable_id])
    end

    def deliberation_destination(row)
      document = new_record("strategy_deliberations", row[:record_id]) or return nil
      parent = document.recording.parent or return nil # dossier « Délibérations »
      { parent: parent, title: row[:filename].to_s,
        created_at: row[:created_at], updated_at: row[:created_at] }
    end

    def new_record(table, legacy_id)
      return nil if legacy_id.blank?
      LegacyRef.for(table, legacy_id)&.new_record
    end

    # Vault du projet, installé au besoin (idempotent — patron Structurel).
    def vault_root!(project)
      tool = project.tools.find_by(kind: "vault") || project.install_tool!(kind: "vault", creator: creator)
      tool.root_recording
    end

    # Ligne legacy d'une table annexe, indexée par id (tables minuscules : 59
    # academy_training_documents, 6 guild_documents, 45 design_project_documents,
    # ~8 album_media_items, 6 albums). Ligne absente → KeyError, skip loggé.
    def side_row!(table, id)
      side_rows(table).fetch(id)
    end

    def side_rows(table)
      @side_rows ||= {}
      @side_rows[table] ||= @connection.select_all("SELECT * FROM #{table}")
                                       .to_a.map(&:symbolize_keys).index_by { |r| r[:id] }
    end
  end
end
