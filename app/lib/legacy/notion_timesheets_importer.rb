module Legacy
  # Phase 0b Semos (D36) — reprise des timesheets saisies dans Notion après l'arrêt de
  # la synchronisation de l'ancienne app (18/02/2026), plus les lignes plus anciennes
  # sans « Rémunération » que Michael a reclassées.
  #
  # Source rejouable : `Reference/notion-timesheets-dump.json`, produit le 2026-09-20 à
  # partir de la base Notion « Timesheets (DB) » ET des décisions validées ligne par
  # ligne dans l'artifact d'affectation (personne, projet Terranova, statut). Le dump
  # est la seule source : l'importeur ne parle jamais à Notion.
  #
  # Une ligne du dump porte : `notion_id` (clé d'idempotence, namespace
  # `notion_timesheets`), `worked_on`, `hours`, `title`, `type` (type de prestation),
  # `km`, `status` (benevole | facture | ignore), `member_email` (le membre choisi),
  # `project_id` (le projet Terranova choisi), et — pour les lignes que l'ancienne app
  # avait déjà synchronisées — `legacy_table`/`legacy_id`, la chaîne vers la Timesheet
  # existante (LegacyRef).
  #
  # Ce que fait chaque statut :
  #   • ignore   → rien, compté (`ignored`) ;
  #   • ligne déjà en base (chaîne legacy) → PAS de doublon : on la retrouve par son
  #     LegacyRef, on applique les corrections validées (statut, personne, projet) et
  #     on la lie aussi au namespace Notion ;
  #   • sinon → création via la spine (`Recording.compose!`), `billable` = facturée,
  #     `phase` = type de prestation, description = titre Notion (140 max), datée
  #     de la création Notion.
  #
  # Kilomètres : repris dans `kilometers` (décision Michael 2026-09-21), donc ramassés
  # par le job mensuel de remboursement — c'est voulu : dans Notion, ces trajets sont
  # « À envoyer », personne ne les a encore remboursés. Exception : un trajet dont
  # Notion dit qu'il est déjà « Envoyé » ou « Payé » reste à 0 km dans le champ (sinon
  # le job le rembourserait une seconde fois), la distance est notée dans la
  # description et la ligne est listée dans le rapport (`km_already_reimbursed`).
  #
  # Doublon probable : une ligne à créer dont une Timesheet identique (même personne,
  # même jour, mêmes heures) existe déjà hors chaîne Notion — 5 lignes saisies
  # directement dans Terranova depuis février — est laissée de côté et listée dans le
  # rapport ; Michael tranche à la main. Quand il a tranché « ce n'est pas la même
  # prestation » (ex. CA 2 h et chantier 2 h le même jour), la ligne du dump porte
  # `distinct_from: [recording_id, …]` (l'id que montrent l'API et l'interface) : ces lignes-là ne comptent plus comme jumelles.
  class NotionTimesheetsImporter < Legacy::Importer
    LEGACY_TABLE = "notion_timesheets".freeze

    def initialize(hub:, creator:)
      @hub = hub
      @creator = creator
      @ignored = 0
      @duplicates = []
      @corrections = []
      @unmatched_members = []
      @km_already_reimbursed = []
      super()
    end

    attr_reader :ignored, :duplicates, :corrections, :unmatched_members, :km_already_reimbursed

    def legacy_table = LEGACY_TABLE
    def target_class = Timesheet

    # `rows` = tableau d'objets du dump (clés symboles). Clé d'idempotence = notion_id.
    def run(rows)
      rows = Array(rows).map do |r|
        r = r.symbolize_keys
        r.merge(id: r[:notion_id])
      end
      super(rows)
    end

    def summary
      report.to_h.merge(
        ignored: ignored,
        duplicates: duplicates,
        corrections: corrections,
        unmatched_members: unmatched_members.uniq,
        km_already_reimbursed: km_already_reimbursed
      )
    end

    private

    attr_reader :hub, :creator

    def import_row(row)
      if row[:status].to_s == "ignore"
        @ignored += 1
        return
      end
      super
    end

    # Rien à enrichir au rejeu : une timesheet existante fait foi, seules les
    # corrections validées (after_import_row) la touchent.
    def attributes(_row) = {}

    # Chaîne legacy : la ligne Notion avait été synchronisée par l'ancienne app,
    # puis importée dans Terranova (LegacyRef timesheets / design_project_timesheets).
    def match_existing(row)
      return nil if row[:legacy_table].blank? || row[:legacy_id].blank?
      record = LegacyRef.for(row[:legacy_table], row[:legacy_id])&.new_record
      record.is_a?(Timesheet) ? record : nil
    end

    def build_record(_attrs, row)
      project = project_for(row)
      user = resolve_user(row)
      marker = nil
      if user.nil?
        marker = row[:member_email].presence || row[:notion_member].to_s
        @unmatched_members << marker
        user = creator
      end
      if (twin = duplicate_of(row, user))
        @duplicates << { notion_id: row[:id], timesheet_id: twin.id, worked_on: row[:worked_on], hours: row[:hours], user: user.email_address }
        return nil
      end

      project.update!(time_tracking_enabled: true) unless project.time_tracking_enabled?
      sheet = Timesheet.new(
        user: user, worked_on: row[:worked_on], hours: row[:hours],
        billable: billable?(row), phase: row[:type].presence, kilometers: kilometers(row),
        description: description(row, marker),
        **timestamp_attributes(row)
      )
      title = marker ? "[Notion : #{marker}] — #{sheet.hours} h" : sheet.recording_title
      Recording.compose!(bucket: project, creator: creator, recordable: sheet, title: title).recordable
    end

    # Corrections validées dans l'artifact, appliquées à toute ligne déjà en base
    # (chaîne legacy ou rejeu) — idempotentes : rien n'est réécrit si rien ne change.
    def after_import_row(timesheet, row, _ref)
      changes = {}
      changes[:billable] = billable?(row) if timesheet.billable != billable?(row)
      user = resolve_user(row)
      changes[:user] = user if user && timesheet.user_id != user.id
      km = kilometers(row)
      changes[:kilometers] = km if km.positive? && timesheet.kilometers.to_i.zero? && timesheet.mileage_claim_id.nil?
      if changes.any?
        timesheet.update!(changes)
        timesheet.recording.update!(title: timesheet.recording_title) if changes.key?(:user)
      end

      project = project_for(row)
      moved = false
      if timesheet.recording.bucket_id != project.id
        move_to!(timesheet.recording, project)
        moved = true
      end

      return if changes.empty? && !moved
      @corrections << { notion_id: row[:id], timesheet_id: timesheet.id, changes: changes.keys + (moved ? [ :project ] : []) }
    end

    # Une timesheet est composée sans parent (`Timesheet.compose_for!`) : elle n'est
    # pas « movable » au sens de `Recording#move_to_project!` (qui exige un parent
    # racine d'outil). Déplacer = changer de bucket, elle ET sa descendance
    # (commentaires), la règle n°2 de `move_to_project!`.
    def move_to!(recording, project)
      project.update!(time_tracking_enabled: true) unless project.time_tracking_enabled?
      Recording.transaction do
        recording.update!(bucket: project)
        recording.children.find_each { |child| child.update!(bucket: project) }
      end
    end

    def project_for(row)
      hub.projects.find_by(id: row[:project_id]) ||
        raise(KeyError, "projet #{row[:project_id].inspect} introuvable dans le hub #{hub.slug}")
    end

    def resolve_user(row)
      email = row[:member_email].to_s.strip.downcase
      return nil if email.blank?
      Member.find_by(email: email)&.user || User.find_by(email_address: email)
    end

    def billable?(row) = row[:status].to_s == "facture"

    KM_ALREADY_REIMBURSED = %w[Envoyé Payé].freeze

    def km_reimbursed_elsewhere?(row) = KM_ALREADY_REIMBURSED.include?(row[:km_status].to_s)

    def kilometers(row)
      km = row[:km].to_f.round
      return 0 unless km.positive?
      if km_reimbursed_elsewhere?(row)
        @km_already_reimbursed << { notion_id: row[:id], km: km, status: row[:km_status] } unless km_already_reimbursed.any? { |k| k[:notion_id] == row[:id] }
        return 0
      end
      km
    end

    def duplicate_of(row, user)
      Timesheet.where(user: user, worked_on: row[:worked_on], hours: row[:hours])
               .where.not(id: LegacyRef.where(legacy_table: LEGACY_TABLE, new_type: "Timesheet").select(:new_id))
               .where.not(id: Recording.where(id: Array(row[:distinct_from]), recordable_type: "Timesheet").select(:recordable_id))
               .first
    end

    def description(row, marker)
      parts = []
      parts << "[Notion : #{marker}]" if marker
      parts << row[:title].to_s.strip.presence
      parts << "#{row[:km].to_f.round} km (#{row[:km_status].to_s.downcase} via Notion)" if row[:km].to_f.positive? && km_reimbursed_elsewhere?(row)
      text = parts.compact.join(" · ")
      text.presence&.truncate(Timesheet::NOTE_MAX)
    end

    # Datée de sa création Notion, pas du jour de l'import.
    def timestamp_attributes(row)
      return {} if row[:notion_created_at].blank?
      at = Time.zone.parse(row[:notion_created_at].to_s)
      at ? { created_at: at, updated_at: at } : {}
    end
  end
end
