module Legacy
  # C1 (plan §3bis) — ré-attachement des binaires ActiveStorage legacy, run réel
  # 2026-07-06. Les tables `active_storage_attachments`/`_blobs` legacy servent de
  # MAPPING record→fichier (règle transversale, LegacyDisposition 2026-07-06) :
  # chaque fichier est relu depuis LEGACY_STORAGE_ROOT (l'archive disque du
  # serveur legacy, layout xx/yy/clé) et attaché VIA LE MODÈLE (`attach`) à
  # l'enregistrement cible résolu par LegacyRef — la cible génère ses propres
  # blobs/clés, rien n'est copié tel quel.
  #
  # Ce volet couvre les types à attachement DIRECT (la cible porte l'attachment) :
  #
  #   Expense.document                    → Expense#document          (421)
  #   Plant::Species.silhouette_illustration → Species#silhouette_illustration (400)
  #   Design::PlantingPlan.background_image  → Concept#background     (3)
  #   Revenue.documents (pluriel legacy)  → Revenue#document (singulier — 1er
  #                                         fichier ; suivants comptés #extra)
  #   Member.avatar_image                 → member.user.avatar        (4 ; membre
  #                                         sans User → différé)
  #   Contact.avatar_image                → member.avatar_image       (M.1b ; le
  #                                         contact legacy résout un Member via le
  #                                         LegacyRef "contact_profiles" posé par
  #                                         Legacy::ContactProfileImporter — pas
  #                                         "contacts", réservé au CRM)
  #   Academy::TrainingDocument.file      → training_document.file    (M.1b ; le
  #                                         recordable TrainingDocument est créé
  #                                         par Legacy::Academy::TrainingDocument-
  #                                         Importer, LegacyRef "academy_training_
  #                                         documents" — le binaire y atterrit ici)
  #
  # Volet 2 (UploadFilesImporter, classe sœur) : les binaires de type document
  # → Upload de la spine — comptés ici dans #upload_scope (couverts par le même
  # run rake, section volet 2). Hors périmètre : NotionAsset (Phase 11),
  # VariantRecord (régénérés), Organization.logo (pas de cible), MarketplaceListing
  # (⛔) — comptés dans #out_of_scope. ActionText::RichText.embeds (images inline
  # d'un contenu riche legacy) : AUSSI hors périmètre du socle — le corps HTML est
  # porté par les importeurs de domaine (Importer.rich_body, colonne scalaire), mais
  # une image embarquée n'a AUCUN point d'ancrage résoluble (les RichText 2026 sont
  # créées implicitement, sans LegacyRef) : sa ré-attache relève de la matrice de
  # disposition (SGID à réécrire), pas de ce socle. Comptée dans #out_of_scope.
  #
  # Invariants : idempotence stricte par LegacyRef namespacé
  # ("active_storage_attachments", id legacy → ActiveStorage::Attachment cible) ;
  # GATE de fidélité binaire : le checksum MD5 du nouveau blob DOIT égaler le
  # checksum legacy (même octets), sinon compté #checksum_mismatches ; fichier
  # absent de l'archive → #missing_files (listé, jamais silencieux).
  class AttachmentImporter
    DIRECT_TARGETS = {
      # #389 — Expense/Revenue portent désormais PLUSIEURS justificatifs : on vise
      # la vraie collection `documents`, pas la façade de compat mono-pièce.
      %w[Expense document]                        => { legacy_table: "expenses",       attach: ->(r) { r.documents } },
      %w[Plant::Species silhouette_illustration]  => { legacy_table: "plant_species",  attach: ->(r) { r.silhouette_illustration } },
      # #1325 — une scène porte une LISTE de fonds : l'import vise celui PAR
      # DÉFAUT, créé au besoin. `single?` continue de protéger le premier arrivé,
      # donc un second passage ne remplace jamais le fichier déjà importé.
      %w[Design::PlantingPlan background_image]   => { legacy_table: "design_planting_plans", attach: ->(r) { r.import_background_slot&.image } },
      %w[Revenue documents]                       => { legacy_table: "revenues",       attach: ->(r) { r.documents } },
      %w[Member avatar_image]                     => { legacy_table: "members",        attach: ->(r) { r.user&.avatar } },
      %w[Contact avatar_image]                    => { legacy_table: "contact_profiles", attach: ->(r) { r.avatar_image } },
      %w[Academy::TrainingDocument file]          => { legacy_table: "academy_training_documents", attach: ->(r) { r.file } }
    }.freeze

    # Purement documentaire (le tri réel se fait par absence de règle DIRECT_TARGETS
    # ci-dessus + appartenance à UploadFilesImporter::RECORD_TYPES). Contact.avatar_image
    # a désormais une cible (Member) → retiré. ActiveStorage::VariantRecord = variantes
    # régénérées ; ActionText::RichText = embeds inline (cf. entête).
    OUT_OF_SCOPE_TYPES = %w[NotionAsset ActiveStorage::VariantRecord ActionText::RichText
                            Organization MarketplaceListing].freeze

    attr_reader :attached, :unchanged, :deferred, :extra, :out_of_scope, :upload_scope,
                :missing_files, :checksum_mismatches, :errors

    def initialize(storage_root: ENV.fetch("LEGACY_STORAGE_ROOT"), connection: PlantExtractor.legacy_connection)
      @storage_root = Pathname(storage_root)
      @connection = connection
      @attached = 0
      @unchanged = 0
      @deferred = 0
      @extra = 0
      @out_of_scope = Hash.new(0)
      @upload_scope = Hash.new(0)
      @missing_files = []
      @checksum_mismatches = []
      @errors = []
    end

    def run
      rows.each do |row|
        rule = DIRECT_TARGETS[[ row[:record_type], row[:name] ]]
        if rule.nil?
          counter = UploadFilesImporter::RECORD_TYPES.include?(row[:record_type]) ? @upload_scope : @out_of_scope
          counter["#{row[:record_type]}.#{row[:name]}"] += 1
          next
        end
        import_attachment(row, rule)
      rescue ActiveRecord::ActiveRecordError, IOError, SystemCallError => e
        @errors << { attachment_id: row[:id], error: "#{e.class}: #{e.message.to_s.truncate(160)}" }
        Rails.logger.warn("[Legacy::AttachmentImporter] SKIP attachment##{row[:id]} — #{e.class}: #{e.message}")
      end
      Rails.logger.info("[Legacy::AttachmentImporter] #{summary}")
      summary
    end

    def summary
      {
        attached: attached, unchanged: unchanged, deferred: deferred, extra_skipped: extra,
        missing_files: missing_files, checksum_mismatches: checksum_mismatches,
        out_of_scope: out_of_scope, upload_scope: upload_scope, errors: errors
      }
    end

    private

    def rows
      @connection.select_all(<<~SQL).to_a.map(&:symbolize_keys)
        SELECT a.id, a.record_type, a.record_id, a.name,
               b.key, b.filename, b.content_type, b.checksum, b.byte_size
        FROM active_storage_attachments a
        JOIN active_storage_blobs b ON b.id = a.blob_id
        ORDER BY a.record_type, a.id
      SQL
    end

    def import_attachment(row, rule)
      if LegacyRef.for("active_storage_attachments", row[:id])
        @unchanged += 1
        return
      end

      target_ref = LegacyRef.for(rule[:legacy_table], row[:record_id])
      attachable = target_ref && rule[:attach].call(target_ref.new_record)
      if attachable.nil?
        @deferred += 1 # cible pas (encore) importée, ou membre sans User — rejouable
        return
      end
      if attachable.respond_to?(:attached?) && attachable.attached? && single?(attachable)
        @extra += 1 # cible singulière déjà servie (Revenue.documents pluriel legacy)
        return
      end

      # Layout disque ActiveStorage : <racine>/ab/cd/abcd… (2 niveaux de 2 chars).
      path = @storage_root.join(row[:key][0, 2], row[:key][2, 2], row[:key])
      unless path.file?
        @missing_files << { attachment_id: row[:id], key: row[:key], filename: row[:filename] }
        return
      end

      new_attachment = nil
      File.open(path, "rb") do |io|
        new_attachment = attachable.attach(
          io: io, filename: row[:filename].to_s, content_type: row[:content_type].presence
        )
      end
      blob = latest_blob_for(attachable)
      if blob && blob.checksum != row[:checksum]
        @checksum_mismatches << { attachment_id: row[:id], filename: row[:filename] }
      end
      LegacyRef.link!("active_storage_attachments", row[:id], latest_attachment_for(attachable))
      @attached += 1
    end

    # `attach` sur has_one remplace ; on ne veut JAMAIS remplacer un fichier déjà
    # attaché (prod vivante fait foi + Revenue pluriel→singulier : le 1er gagne).
    def single?(attachable)
      attachable.is_a?(ActiveStorage::Attached::One)
    end

    def latest_blob_for(attachable)
      attachable.is_a?(ActiveStorage::Attached::One) ? attachable.blob : attachable.blobs.last
    end

    def latest_attachment_for(attachable)
      attachable.is_a?(ActiveStorage::Attached::One) ? attachable.attachment : attachable.attachments.last
    end
  end
end
