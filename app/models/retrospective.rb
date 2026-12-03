# Une rétrospective de projet (Michael, 2026-10-27) — la trame « Rétro de fin de
# projet — Design Labs » rendue jouable dans l'outil « Rétrospective » :
#
#   Préparation  date, facilitateur·rice, fiche projet (prévu / réel) et
#                feedback client ;
#   Étape 1      Timeline — post-its verts et rouges, moments clés, tensions ;
#   Étape 2      After Action Review — 4 axes × 4 questions ;
#   Étape 3      KISS — post-its Keep / Improve / Start / Stop, 3 gommettes ;
#   Étape 4      Décisions — 3 actions au plus, chacune une TÂCHE du projet
#                (responsable + échéance), cochée là où on coche les tâches ;
#   Suivi        la checklist de capitalisation et la date de la visite à 1 an.
#
# Les champs de la trame sont des colonnes simples (textes) ou des jsonb bornés
# par les constantes ci-dessous : une clé qui n'y figure pas n'est jamais écrite.
class Retrospective < ApplicationRecord
  include Recordable

  KINDS = %w[end_of_project follow_up].freeze
  SHEET_ROWS = %w[client client_type dates hours budget deliverables team].freeze
  SHEET_COLUMNS = %w[planned actual].freeze
  AAR_AXES = %w[time_budget expectations quality collaboration].freeze
  AAR_COLUMNS = %w[planned happened why lesson].freeze
  CHECKLIST_ITEMS = %w[archive templates playbook thanks follow_up_visit].freeze
  OBSERVATIONS = %w[survival ownership differently].freeze
  TEXT_FIELDS = %w[client_rating client_liked client_wished key_moments tensions].freeze
  # « 3 actions maximum » et « 3 gommettes par personne » : la trame.
  MAX_ACTIONS = 3
  VOTES_PER_PERSON = 3

  belongs_to :facilitator, class_name: "User", optional: true
  belongs_to :actions_list, class_name: "Recording", optional: true

  validates :kind, inclusion: { in: KINDS }

  # ── Naître ──────────────────────────────────────────────────────────────────
  #
  # Une porte pour l'écran et l'API : la rétro naît sous la racine de l'outil,
  # sa fiche projet préremplie, sa créatrice abonnée, la naissance au journal.
  def self.start!(board, creator:, title: nil, kind: "end_of_project", held_on: nil, facilitator_id: nil)
    kind = KINDS.include?(kind.to_s) ? kind.to_s : "end_of_project"
    recording = Recording.compose!(bucket: board.bucket, creator: creator, parent: board,
                                   recordable: new(kind: kind, held_on: held_on.presence),
                                   title: title.presence || I18n.t("retrospectives.default_title.#{kind}"))
    retro = recording.recordable
    retro.apply_fields!(facilitator_id: facilitator_id) if facilitator_id.present?
    retro.prefill_project_sheet!
    recording.subscribe!(creator)
    recording.record_event!(actor: creator, action: "created")
    recording
  end

  # « Préparer la rétro de suivi » — même trame, datée de la visite de suivi.
  def start_follow_up!(creator:)
    self.class.start!(recording.parent, creator: creator, kind: "follow_up", held_on: follow_up_on,
                                        facilitator_id: facilitator_id)
  end

  def follow_up? = kind == "follow_up"

  # Les écrans de la rétro, un par étape (Michael, 2026-10-27 : tout sur une
  # page, c'est trop d'un coup). Les observations n'existent qu'en suivi.
  def steps
    [ "prep", ("observations" if follow_up?), "timeline", "aar", "kiss", "decisions", "follow" ].compact
  end

  def sheet(row, column) = project_sheet.dig(row.to_s, column.to_s).to_s
  def aar_cell(axis, column) = aar.dig(axis.to_s, column.to_s).to_s
  def checked?(item) = checklist[item.to_s] == true
  def observation(key) = follow_up_observations[key.to_s].to_s

  # ── Écrire un champ de la trame ────────────────────────────────────────────
  #
  # Une seule porte pour l'écran (enregistrement champ par champ) et l'API
  # (PATCH /recordings/{id}). Les clés inconnues sont ignorées.
  def apply_fields!(attrs)
    attrs = attrs.respond_to?(:to_unsafe_h) ? attrs.to_unsafe_h : attrs.to_h
    attrs = attrs.with_indifferent_access
    changes = attrs.slice(*TEXT_FIELDS)
    changes[:held_on] = attrs[:held_on].presence if attrs.key?(:held_on)
    changes[:follow_up_on] = attrs[:follow_up_on].presence if attrs.key?(:follow_up_on)
    changes[:kind] = attrs[:kind] if attrs[:kind].present?
    changes[:facilitator_id] = facilitator_from(attrs[:facilitator_id]) if attrs.key?(:facilitator_id)
    changes[:project_sheet] = merge_grid(project_sheet, attrs[:project_sheet], SHEET_ROWS, SHEET_COLUMNS) if attrs[:project_sheet].present?
    changes[:aar] = merge_grid(aar, attrs[:aar], AAR_AXES, AAR_COLUMNS) if attrs[:aar].present?
    changes[:checklist] = merge_flags(checklist, attrs[:checklist]) if attrs[:checklist].present?
    if attrs[:follow_up_observations].present?
      changes[:follow_up_observations] = follow_up_observations.merge(
        attrs[:follow_up_observations].to_h.stringify_keys.slice(*OBSERVATIONS).transform_values(&:to_s)
      )
    end
    update!(changes)
  end

  # ── Les post-its ────────────────────────────────────────────────────────────

  def notes = recording.children.where(recordable_type: "RetroNote").active.includes(:recordable, :creator).order(:created_at)

  def notes_of(kind) = notes.select { |r| r.recordable.kind == kind.to_s }

  def votes_left(user)
    used = RetroNote.where(id: notes.map(&:recordable_id)).where("? = ANY(voter_ids)", user.id).count
    VOTES_PER_PERSON - used
  end

  def add_note!(kind:, text:, creator:)
    Recording.compose!(bucket: recording.bucket, creator: creator, parent: recording,
                       recordable: RetroNote.new(kind: kind), title: text.to_s.squish)
  end

  # ── Les actions décidées : des tâches du projet ─────────────────────────────
  #
  # Une action sans responsable ni échéance n'est pas une action (la trame). On
  # les range dans une liste de tâches du projet, « Actions — <titre de la
  # rétro> », créée à la première action ; le projet qui n'a pas encore d'outil
  # To-dos en reçoit un. Ainsi l'action arrive dans « Mes tâches » de la
  # personne responsable, avec ses rappels, et se coche au même endroit.
  def actions
    return [] unless actions_list&.status == "active"

    Recording.where(parent_id: actions_list.id, recordable_type: "Todo").active
             .includes(recordable: :assignees).order(:position, :id).to_a
  end

  def actions_full? = actions.size >= MAX_ACTIONS

  # Le plafond, tenu sous verrou : deux ajouts simultanés ne font pas une 4e.
  class ActionsFull < StandardError; end

  # Les responsables demandés qui ne peuvent pas voir le projet
  # (`Project#assignable_users`, la même borne que l'assignation d'une tâche) :
  # leur poser une action leur notifierait le titre d'un projet fermé, voire
  # d'un autre hub. Les deux portes (écran v1 et API) refusent avant d'écrire.
  def foreign_assignee_ids(ids)
    demandes = Array(ids).reject(&:blank?).map(&:to_i).uniq
    demandes - recording.bucket.assignable_users.where(id: demandes).pluck(:id)
  end

  def add_action!(title:, creator:, assignee_ids: [], due_on: nil)
    with_lock do
      raise ActionsFull if actions_full?

      TodoComposer.add!(actions_list!(creator), creator: creator,
                        attrs: { title: title, due_on: due_on, assignee_ids: Array(assignee_ids).reject(&:blank?) })
    end
  end

  def actions_list!(creator)
    return actions_list if actions_list&.status == "active"

    project = recording.bucket
    todoset = project.tools.where(kind: "todoset").ordered.map(&:root_recording)
                     .find { |r| r&.status == "active" }
    todoset ||= project.install_tool!(kind: "todoset", creator: creator).root_recording
    list = Todolist.add_to!(todoset, creator: creator,
                                     title: I18n.t("retrospectives.actions_list_title", title: recording.title))
    update!(actions_list: list)
    list
  end

  # ── Préremplir la fiche projet ──────────────────────────────────────────────
  #
  # Ce que My Semisto sait déjà du projet : les dates prévues, les heures
  # saisies, le devis et le facturé (projets de design), l'équipe. Le reste se
  # remplit à la main ; tout reste modifiable.
  def prefill_project_sheet!
    project = recording.bucket
    feuille = Hash.new { |h, k| h[k] = {} }
    feuille["client"]["planned"] = project.name
    if project.starts_on || project.ends_on
      feuille["dates"]["planned"] = [ project.starts_on, project.ends_on ].map { |d| d ? I18n.l(d) : "?" }.join(" → ")
    end
    sheets = project.recordings.where(recordable_type: "Timesheet").active.preload(recordable: :user).map(&:recordable)
    heures = sheets.sum { |t| t.hours.to_f }
    feuille["hours"]["actual"] = I18n.t("retrospectives.hours_value", count: heures.round(1)) if heures.positive?
    if project.design?
      report = Financio::ProjectReport.new(project)
      feuille["budget"]["planned"] = money(report.quote_cents) if report.quote_cents.to_i.positive?
      feuille["budget"]["actual"] = money(report.invoiced_cents) if report.invoiced_cents.positive?
    end
    equipe = project.members.reject(&:ai?).map(&:display_name).sort
    feuille["team"]["planned"] = equipe.join(", ") if equipe.any?
    intervenants = sheets.map(&:user).compact.uniq.reject(&:ai?).map(&:display_name).sort
    feuille["team"]["actual"] = intervenants.join(", ") if intervenants.any?
    update!(project_sheet: feuille.to_h)
  end

  private

  def money(cents) = ActiveSupport::NumberHelper.number_to_currency(cents / 100.0, unit: "€", format: "%n %u", delimiter: " ", separator: ",", precision: 0)

  def facilitator_from(id)
    return nil if id.blank?

    recording.bucket.assignable_users.find_by(id: id)&.id
  end

  def merge_grid(courant, brut, lignes, colonnes)
    brut = brut.respond_to?(:to_unsafe_h) ? brut.to_unsafe_h : brut.to_h
    resultat = courant.deep_dup
    brut.stringify_keys.slice(*lignes).each do |ligne, cellules|
      next unless cellules.respond_to?(:to_h)

      cellules = cellules.respond_to?(:to_unsafe_h) ? cellules.to_unsafe_h : cellules.to_h
      resultat[ligne] = resultat.fetch(ligne, {}).merge(cellules.stringify_keys.slice(*colonnes).transform_values(&:to_s))
    end
    resultat
  end

  def merge_flags(courant, brut)
    brut = brut.respond_to?(:to_unsafe_h) ? brut.to_unsafe_h : brut.to_h
    courant.merge(brut.stringify_keys.slice(*CHECKLIST_ITEMS).transform_values { ActiveModel::Type::Boolean.new.cast(_1) || false })
  end
end
