module Legacy
  module Academy
    # Phase 9.4 (ISC-244.1 solde / ISC-211) — `academy/training_document` →
    # `TrainingDocument` (recordable) dans le bucket de l'activité importée.
    #
    # Comme le dépôt portail (MySemisto::DocumentDeposit), le document est composé
    # dans le bucket du PROJET (bucket = activité, PAS de parent d'outil) ; c'est ce
    # qui le rend visible sur la fiche (MySemisto::ActivityDocuments filtre par
    # bucket_id). « Partage membre ON par défaut » (décision ISA ISC-229) : il n'y a
    # PAS de drapeau par document — tout document actif d'une activité est visible
    # par ses membres inscrits (exposition STRUCTURELLE). L'import est donc partagé
    # par construction, sans colonne dédiée.
    #
    #   academy_training_documents.training_id → projet (via LegacyRef) — REQUISE
    #   academy_training_documents.session_id  → ScheduleEntry (via LegacyRef) — OPT.
    #   academy_training_documents.name        → name (fallback : nom de fichier d'url, sinon "Document")
    #   academy_training_documents.uploaded_by → uploaded_by (team|trainer, défaut team)
    #   academy_training_documents.uploaded_at → uploaded_at (fallback : created_at, sinon maintenant)
    #
    # BINAIRES. Deux cas legacy (« url OU file ») :
    #   • FICHIER ActiveStorage : le ré-attachement est TRANSVERSAL et CÂBLÉ (M.1b) —
    #     Legacy::AttachmentImporter (lecture `active_storage_*` + archive disque)
    #     porte la règle DIRECT_TARGETS `["Academy::TrainingDocument","file"] →
    #     academy_training_documents / doc.file`, résolue via le LegacyRef
    #     `academy_training_documents` posé ici. Le binaire s'attache sur CE recordable
    #     (plus d'Upload dédoublé dans le volet 2 — cf. UploadFilesImporter).
    #   • URL EXTERNE (`url` legacy, sans fichier) : le modèle 2026 n'a PAS de
    #     colonne url (un TrainingDocument = un fichier). L'URL ne peut donc pas être
    #     portée ; elle est CONSIGNÉE (jamais perdue silencieusement — M6) dans
    #     #external_url_documents pour le rapport de réconciliation. Le document de
    #     métadonnées (nom/dépôt) est créé quand même.
    # Dans les deux cas, seules les MÉTADONNÉES sont importées ici — le binaire suit.
    class TrainingDocumentImporter < BaseImporter
      # {legacy_id, url} des documents legacy à URL externe (pas de colonne cible).
      attr_reader :external_url_documents

      def initialize(hub:, creator:)
        @external_url_documents = []
        super
      end

      def legacy_table = "academy_training_documents"
      def target_class = TrainingDocument

      private

      # Métadonnées portées sur le Recording (title) / posées à la création — rien
      # d'enrichissable au rejeu (la prod vivante fait foi).
      def attributes(_row) = {}

      def build_record(_attrs, row)
        project = resolve_project(row, row[:training_id])
        return nil unless project # formation pas encore importée → différé (loggé), rejouable

        session = resolve_session(row)
        @external_url_documents << { id: row[:id], url: row[:url] } if row[:url].present?

        document = TrainingDocument.new(
          name: document_name(row),
          schedule_entry_id: session&.id,
          uploaded_by: uploaded_by(row),
          uploaded_at: row[:uploaded_at].presence || row[:created_at].presence || Time.current
        )
        Recording.compose!(bucket: project, creator: creator, recordable: document, title: document.name).recordable
      end

      # Session rattachée (optionnelle) — résolue via LegacyRef ; absente → nil (le
      # document reste « Général »). Comme elle vit dans le même projet, la validation
      # modèle session_belongs_to_activity passe.
      def resolve_session(row)
        return nil if row[:session_id].blank?
        resolve!(row, fk_column: "session_id", legacy_table: "academy_training_sessions", legacy_id: row[:session_id])
      end

      def document_name(row)
        row[:name].presence || url_basename(row[:url]) || "Document"
      end

      def url_basename(url)
        return nil if url.blank?
        base = File.basename(url.to_s.split("?").first.to_s)
        base.presence
      end

      def uploaded_by(row)
        value = row[:uploaded_by].to_s
        TrainingDocument::UPLOADED_BY.include?(value) ? value : "team"
      end
    end
  end
end
