require "uri"
require "cgi"

module Legacy
  # G9.3 (reste) — TÉLÉCHARGE les vraies pièces jointes des pages Notion des
  # événements calendaires et les ATTACHE à la page (`Document`) de l'événement
  # en ActiveStorage (embeds ActionText dans le corps du Document).
  #
  # ⚠️ Contrairement à Legacy::NotionCalendarImporter, cet importeur interroge
  # l'API Notion officielle EN DIRECT : les URLs de fichiers Notion sont SIGNÉES et
  # expirent (~1 h) — impossible de les figer dans un dump. Le token vient de
  # `ENV["NOTION_TOKEN"]` (jamais logué), hub cible = Semisto (comme l'importeur
  # calendrier). Ne modifie PAS l'importeur calendrier.
  #
  # Correspondance événement → page Notion : la LegacyRef `notion_calendar`
  # (namespace de l'importeur calendrier) mappe chaque ScheduleEntry vers l'URL
  # Notion qui l'a créé (legacy_id = URL). On en extrait le page_id (32 hex).
  #
  # Pour chaque page Notion : on liste récursivement ses blocs, on retient les
  # blocs `file` / `image` / `pdf` HÉBERGÉS Notion (clé `file` ; les `external`
  # sont ignorés), on télécharge chaque fichier, on crée un ActiveStorage::Blob et
  # on APPEND un embed ActionText au corps du Document de l'événement.
  #
  # Idempotence : on ne ré-attache pas un fichier déjà présent (skip si un blob de
  # même filename est déjà attaché au corps du Document). Rejeu = zéro doublon.
  #
  # Robustesse : une erreur (téléchargement, 404, page introuvable) est capturée
  # PAR ÉVÉNEMENT / PAR FICHIER — elle est journalisée dans le rapport et n'arrête
  # jamais le run complet.
  class NotionAttachmentsImporter
    LEGACY_TABLE = "notion_calendar".freeze
    FILE_BLOCK_TYPES = %w[file image pdf].freeze
    DEFAULT_CONTENT_TYPE = "application/octet-stream".freeze

    Report = Struct.new(
      :events_processed, :events_with_files, :files_attached, :files_skipped_existing,
      :files_ignored_external, :pages_created, :errors,
      keyword_init: true
    ) do
      def to_h
        {
          events_processed: events_processed, events_with_files: events_with_files,
          files_attached: files_attached, files_skipped_existing: files_skipped_existing,
          files_ignored_external: files_ignored_external, pages_created: pages_created,
          errors: errors
        }
      end
    end

    attr_reader :report

    # `client` injectable (test) : doit répondre à `descendant_blocks(page_id)` et
    # `download(url)`. Défaut : le vrai NotionClient sur ENV["NOTION_TOKEN"].
    def initialize(hub:, creator:, client: nil)
      @hub = hub
      @creator = creator
      @client = client || NotionClient.new(token: ENV["NOTION_TOKEN"])
      @report = Report.new(
        events_processed: 0, events_with_files: 0, files_attached: 0,
        files_skipped_existing: 0, files_ignored_external: 0, pages_created: 0, errors: []
      )
    end

    def run
      legacy_refs.find_each do |ref|
        process_ref(ref)
      rescue StandardError => e
        log_error(ref.legacy_id, "#{e.class}: #{e.message.to_s.truncate(200)}")
      end
      Rails.logger.info("[Legacy::NotionAttachmentsImporter] #{report.to_h}")
      report
    end

    private

    attr_reader :hub, :creator, :client

    # Toutes les LegacyRef d'événements calendaires Notion → ScheduleEntry.
    # Le filtrage par hub se fait à la volée (une ref peut pointer un événement
    # d'un autre hub en théorie — jamais de fuite inter-hub).
    def legacy_refs
      LegacyRef.where(legacy_table: LEGACY_TABLE, new_type: "ScheduleEntry")
    end

    def process_ref(ref)
      entry = ref.new_record
      return unless entry.is_a?(ScheduleEntry)
      return unless in_hub?(entry)

      page_id = notion_page_id(ref.legacy_id)
      return if page_id.blank?

      files = notion_files(page_id)
      @report.events_processed += 1
      return if files.empty?

      @report.events_with_files += 1
      document = entry.page || create_page(entry)
      return if document.nil?

      attach_files(document, files, event_key: ref.legacy_id)
    end

    def in_hub?(entry)
      entry.recording&.bucket&.hub_id == hub.id
    end

    # Extrait le page_id Notion (32 hex, avec ou sans tirets) de l'URL de la page.
    def notion_page_id(url)
      hex = url.to_s.gsub("-", "").scan(/[0-9a-fA-F]{32}/).last
      hex&.downcase
    end

    # Blocs fichier HÉBERGÉS Notion de la page (récursion + pagination déléguées au
    # client). Ignore les `external` (comptés au rapport). Retourne des Hash
    # `{ name:, url: }`.
    def notion_files(page_id)
      blocks = client.descendant_blocks(page_id)
      Array(blocks).filter_map { |block| file_from_block(block) }
    end

    def file_from_block(block)
      type = block["type"]
      return nil unless FILE_BLOCK_TYPES.include?(type)

      payload = block[type] || {}
      hosting = payload["type"] # "file" (hébergé Notion) ou "external"
      if hosting == "external"
        @report.files_ignored_external += 1
        return nil
      end
      return nil unless hosting == "file"

      url = payload.dig("file", "url")
      return nil if url.blank?

      { name: payload["name"].presence || filename_from_url(url), url: url }
    end

    def filename_from_url(url)
      path = URI.parse(url).path
      name = CGI.unescape(File.basename(path.to_s))
      name.presence || "piece-jointe"
    rescue URI::InvalidURIError
      "piece-jointe"
    end

    # Crée la page (Document) de l'événement si elle manque (mêmes mécanique/patron
    # que l'importeur calendrier : Document enfant de la Recording de l'événement).
    def create_page(entry)
      entry_recording = entry.recording
      return nil if entry_recording.nil?

      document = Recording.compose!(
        bucket: entry_recording.bucket, creator: creator, parent: entry_recording,
        recordable: Document.new, title: "Compte-rendu — #{entry_recording.title}"
      ).recordable
      @report.pages_created += 1
      document
    end

    def attach_files(document, files, event_key:)
      existing = existing_filenames(document)
      appended_html = +""

      files.each do |file|
        if existing.include?(file[:name])
          @report.files_skipped_existing += 1
          next
        end

        begin
          blob = build_blob(file)
        rescue StandardError => e
          log_error("#{event_key} :: #{file[:name]}", "#{e.class}: #{e.message.to_s.truncate(200)}")
          next
        end

        appended_html << ActionText::Attachment.from_attachable(blob).to_html
        existing << file[:name] # dédoublonne aussi au sein du même run
        @report.files_attached += 1
      end

      return if appended_html.empty?

      document.update!(body: "#{current_body_html(document)}#{appended_html}")
    end

    # Noms de fichiers déjà attachés au corps du Document (idempotence).
    def existing_filenames(document)
      rich_text = document.body
      return Set.new if rich_text.nil?

      rich_text.body.attachables.filter_map do |attachable|
        attachable.filename.to_s if attachable.respond_to?(:filename)
      end.to_set
    end

    # HTML courant du corps (chaîne vide si la page vient d'être créée sans corps).
    def current_body_html(document)
      document.body&.to_trix_html.to_s
    end

    def build_blob(file)
      data = client.download(file[:url])
      ActiveStorage::Blob.create_and_upload!(
        io: StringIO.new(data),
        filename: file[:name],
        content_type: guess_content_type(file[:name])
      )
    end

    def guess_content_type(filename)
      Marcel::MimeType.for(name: filename) || DEFAULT_CONTENT_TYPE
    end

    def log_error(key, message)
      @report.errors << { id: key, error: message }
      Rails.logger.warn("[Legacy::NotionAttachmentsImporter] ERREUR #{key} — #{message}")
    end
  end
end
