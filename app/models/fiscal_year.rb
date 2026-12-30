# Administratio — un EXERCICE comptable d'une structure (audit comptable
# 2026-10-20, priorité 2). Une ASBL tient ses comptes par exercice : par défaut
# l'année civile, ouverte toute l'année, puis contrôlée et CLÔTURÉE. La clôture
# fige le bilan (`closing`, instantané de `FiscalYearReport`) et verrouille les
# pièces datées de l'exercice (`FiscalYearGuarded`) : une correction après
# clôture se passe dans l'exercice ouvert, jamais dans le passé.
#
# Rouvrir reste possible — un admin, avec un motif — parce qu'un comptable le
# demandera un jour ; les deux gestes vont au journal des pièces, avec le bilan
# figé, si bien qu'une réouverture ne s'efface pas.
class FiscalYear < ApplicationRecord
  STATUSES = %w[open closed].freeze

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :structure
  belongs_to :closed_by, class_name: "User", optional: true
  # Priorité 4 — l'AG qui a approuvé les comptes de l'exercice.
  belongs_to :approved_by_assembly, class_name: "GeneralAssembly", optional: true

  validates :starts_on, :ends_on, presence: true
  validates :status, inclusion: { in: STATUSES }
  validate :ends_after_start
  validate :no_overlap
  validate :structure_in_hub
  validate :dates_frozen_once_closed, on: :update

  scope :chronological, -> { order(:starts_on) }
  scope :recent_first, -> { order(starts_on: :desc) }
  scope :closed, -> { where(status: "closed") }
  scope :open, -> { where(status: "open") }
  scope :covering, ->(date) { where("fiscal_years.starts_on <= :d AND fiscal_years.ends_on >= :d", d: date) }

  def closed? = status == "closed"
  def open? = status == "open"
  def over?(today = Date.current) = ends_on < today
  def range = starts_on..ends_on
  def calendar? = starts_on.month == 1 && starts_on.day == 1 && ends_on == starts_on.end_of_year

  # « 2026 » pour une année civile, sinon les deux dates.
  def label
    return starts_on.year.to_s if calendar?
    "#{I18n.l(starts_on)} – #{I18n.l(ends_on)}"
  end

  # Le journal des pièces range un exercice sous sa structure, comme une pièce.
  def journal_hub_id = hub_id
  def journal_structure_id = structure_id
  def piece_reference = I18n.t("administratio.fiscal_years.reference", label: label)

  def previous = structure_years.where(ends_on: ...starts_on).recent_first.first
  def following = structure_years.where("starts_on > ?", ends_on).chronological.first

  def report = FiscalYearReport.new(self)

  # ── Annexe des comptes annuels (priorité 3) ────────────────────────────────
  # Ce que les pièces ne savent pas : les biens durables, stocks, placements et
  # dettes hors pièces (montants en cents, état du patrimoine), les règles
  # d'évaluation, les droits et engagements, les informations complémentaires.
  # Saisie tant que l'exercice est ouvert ; la clôture la fige avec le bilan.
  ANNEX_TEXTS = %w[regles_evaluation droits_engagements informations].freeze
  MANUAL_PATRIMOINE = (FiscalYearReport::AVOIRS + FiscalYearReport::DETTES - FiscalYearReport::COMPUTED).freeze

  def annex_patrimoine = (annex || {}).fetch("patrimoine", {})
  def regles_evaluation = annex.to_h["regles_evaluation"].presence || I18n.t("administratio.fiscal_years.annex.default_rules")

  # Les états légaux à montrer : figés à la clôture, recomptés sinon (et pour un
  # exercice clôturé avant que les états n'existent, recomptés depuis des
  # pièces qui, elles, sont figées).
  def legal = (closed? && closing.to_h["legal"]) || report.legal_snapshot

  def update_annex!(attrs)
    if closed?
      errors.add(:base, :fiscal_year_closed_annex)
      raise ActiveRecord::RecordInvalid, self
    end
    before = annex.to_h.deep_dup
    after = before.deep_dup
    ANNEX_TEXTS.each { |key| after[key] = attrs[key].to_s.strip if attrs.key?(key) }
    if attrs["patrimoine"].is_a?(Hash)
      after["patrimoine"] = MANUAL_PATRIMOINE.index_with { |key| attrs["patrimoine"].key?(key) ? cents_from(attrs["patrimoine"][key]) : annex_patrimoine[key].to_i }
    end
    return self if after == before
    transaction do
      update!(annex: after)
      changes = (before.keys | after.keys).filter_map { |k| [ "annex.#{k}", [ before[k], after[k] ] ] unless before[k] == after[k] }.to_h
      FinanceAuditEvent.record!(self, "updated", changeset: changes)
    end
    self
  end
  def journal_events = FinanceAuditEvent.for_piece(self).chronological

  # L'exercice CLÔTURÉ qui contient `date` pour cette structure, s'il y en a un.
  def self.closed_covering(structure_id, date)
    return if structure_id.nil? || date.nil?
    closed.where(structure_id: structure_id).covering(date).first
  end

  # Les exercices d'une structure, de sa première pièce jusqu'à l'année en cours,
  # créés à la demande (années civiles, à la suite du dernier exercice connu).
  def self.ensure_for(structure, through: Date.current)
    years = structure_years_for(structure)
    first_activity = FiscalYearReport.first_activity_on(structure) || through
    if years.empty?
      start = first_activity.beginning_of_year
      create_span!(structure, start)
      years = structure_years_for(structure)
    end
    while years.first.starts_on > first_activity
      start = years.first.starts_on - 1.year
      create!(hub: structure.hub, structure: structure, starts_on: start, ends_on: years.first.starts_on - 1)
      years = structure_years_for(structure)
    end
    while years.last.ends_on < through
      create_span!(structure, years.last.ends_on + 1)
      years = structure_years_for(structure)
    end
    years
  end

  # Les exercices terminés et encore ouverts du hub : ce qu'il reste à clôturer.
  def self.a_cloturer(hub, today: Date.current)
    hub.fiscal_years.open.where(ends_on: ...today).chronological
  end

  def self.structure_years_for(structure) = where(structure_id: structure.id).chronological.to_a

  def self.create_span!(structure, start)
    create!(hub: structure.hub, structure: structure, starts_on: start, ends_on: start + 1.year - 1.day)
  end
  private_class_method :structure_years_for, :create_span!

  # ── Clôture et réouverture ────────────────────────────────────────────────
  # La clôture refuse tant qu'un contrôle BLOQUANT reste ouvert ; elle fige le
  # bilan tel qu'il est à cet instant et scelle la position du journal.
  def close!(by:)
    raise ActiveRecord::RecordInvalid, self if closed?
    transaction do
      lock!
      summary = report
      unless summary.closable?
        errors.add(:base, :fiscal_year_not_closable)
        raise ActiveRecord::RecordInvalid, self
      end
      update!(status: "closed", closed_at: Time.current, closed_by: by, closing: summary.to_snapshot.merge("closed_by" => FinanceAuditEvent.actor_label(by)))
      event = FinanceAuditEvent.record!(self, "closed", snapshot: closing)
      update_columns(closing: closing.merge("journal_seal" => { "sequence" => event.sequence, "entry_hash" => event.entry_hash }))
    end
    self
  end

  # ── Approbation par l'AG et dépôt (priorité 4) ─────────────────────────────
  # L'AG approuve les comptes dans les six mois de la clôture de l'exercice et
  # vote la décharge des administrateurs ; les comptes approuvés se déposent au
  # greffe dans les trente jours. Seul un exercice clôturé s'approuve : ce sont
  # ses comptes figés que l'AG a eus sous les yeux.
  APPROVAL_DELAY = 6.months
  FILING_DELAY = 30.days

  def approved? = approved_by_assembly_id.present?
  def approval_due_on = ends_on + APPROVAL_DELAY
  def filing_due_on = approved_by_assembly && approved_by_assembly.held_on + FILING_DELAY

  # Où en est la vie légale de l'exercice, après sa fin :
  #   :running     — pas encore fini ;
  #   :to_close    — fini, pas clôturé ;
  #   :to_approve  — clôturé, l'AG ne l'a pas encore approuvé ;
  #   :to_file     — approuvé, pas encore déposé ;
  #   :filed       — déposé.
  def approval_stage(today = Date.current)
    return :running unless over?(today)
    return :to_close if open?
    return :to_approve unless approved?
    filed_on ? :filed : :to_file
  end

  # Le délai du stade en cours est-il dépassé ?
  def approval_late?(today = Date.current)
    case approval_stage(today)
    when :to_close, :to_approve then approval_due_on < today
    when :to_file then filing_due_on < today
    else false
    end
  end

  # Inscrit (ou corrige) l'approbation, la décharge et le dépôt. Journalisé.
  def record_approval!(attrs)
    unless closed?
      errors.add(:base, :fiscal_year_approve_open)
      raise ActiveRecord::RecordInvalid, self
    end
    errors.clear
    before = approval_snapshot
    assign_attributes(attrs.slice("approved_by_assembly_id", "discharge_granted", "filed_on"))
    self.discharge_granted = false unless approved_by_assembly_id
    self.filed_on = nil unless approved_by_assembly_id
    validate_approval
    raise ActiveRecord::RecordInvalid, self if errors.any?
    after = approval_snapshot
    return self if after == before
    transaction do
      save!
      changes = after.filter_map { |key, value| [ "approval.#{key}", [ before[key], value ] ] unless before[key] == value }.to_h
      FinanceAuditEvent.record!(self, "updated", changeset: changes)
    end
    self
  end

  def reopen!(by:, reason:)
    if approved?
      errors.add(:base, :reopen_approved)
      raise ActiveRecord::RecordInvalid, self
    end
    if reason.to_s.strip.blank?
      errors.add(:base, :reopen_reason_required)
      raise ActiveRecord::RecordInvalid, self
    end
    if following&.closed?
      errors.add(:base, :reopen_following_closed)
      raise ActiveRecord::RecordInvalid, self
    end
    transaction do
      FinanceAuditEvent.record!(self, "reopened", snapshot: closing, reason: reason.to_s.strip)
      update!(status: "open", closed_at: nil, closed_by: nil, closing: nil)
    end
    self
  end

  private

  def structure_years = FiscalYear.where(structure_id: structure_id).where.not(id: id)

  def approval_snapshot
    { "assembly_id" => approved_by_assembly_id, "discharge" => discharge_granted, "filed_on" => filed_on&.iso8601 }
  end

  def validate_approval
    assembly = approved_by_assembly
    if approved_by_assembly_id && (assembly.nil? || assembly.structure_id != structure_id)
      errors.add(:approved_by_assembly, :invalid)
    elsif assembly && assembly.held_on <= ends_on
      errors.add(:approved_by_assembly, :fiscal_year_assembly_before_end)
    end
    errors.add(:filed_on, :fiscal_year_filed_before_approval) if filed_on && assembly && filed_on < assembly.held_on
  end

  def ends_after_start
    return if starts_on.nil? || ends_on.nil?
    errors.add(:ends_on, :fiscal_year_after_start) unless ends_on > starts_on
    # Un premier exercice peut durer plus d'un an, jamais plus de deux.
    errors.add(:ends_on, :fiscal_year_too_long) if ends_on > starts_on + 2.years
  end

  def no_overlap
    return if starts_on.nil? || ends_on.nil? || structure_id.nil?
    overlap = structure_years.where("starts_on <= ? AND ends_on >= ?", ends_on, starts_on).exists?
    errors.add(:starts_on, :fiscal_year_overlap) if overlap
  end

  def structure_in_hub
    errors.add(:structure, :invalid) if structure && structure.hub_id != hub_id
  end

  # « 1 234,56 », « 1.234,56 » ou « 1234.56 » → cents ; vide → 0.
  def cents_from(value)
    return value if value.is_a?(Integer)
    text = value.to_s.gsub(/[[:space:]€]/, "")
    text = text.delete(".").tr(",", ".") if text.include?(",")
    text.empty? ? 0 : (BigDecimal(text) * 100).round.to_i
  rescue ArgumentError
    errors.add(:annex, :invalid)
    raise ActiveRecord::RecordInvalid, self
  end

  def dates_frozen_once_closed
    return unless status_in_database == "closed" && (will_save_change_to_starts_on? || will_save_change_to_ends_on?)
    errors.add(:base, :fiscal_year_closed_dates)
  end
end
