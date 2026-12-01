# Administratio — le VERROU d'un exercice clôturé (audit comptable 2026-10-20,
# priorité 2). Une pièce datée d'un exercice clôturé de sa structure ne se crée
# plus, ne se modifie plus et ne se supprime plus ; on ne lui retire pas non
# plus de justificatif (en AJOUTER un reste permis : la pièce n'en est que plus
# complète). Une correction se passe dans l'exercice ouvert.
#
# Restent libres les champs qui ne changent pas le bilan figé : le suivi du
# paiement (une dette de 2025 se paie en 2026), l'affectation analytique, le
# rapprochement. Le paiement lui-même ne se date pas dans un exercice clôturé.
#
# L'inclusion attend `fiscal_date` / `fiscal_date_was` (la date de la pièce
# après et avant le geste) et `fiscal_free_attributes` ; elle peut préciser
# `fiscal_payment_dates`, `fiscal_lines_touched?`, `fiscal_structure_id` et
# `fiscal_structure_id_was`.
module FiscalYearGuarded
  extend ActiveSupport::Concern

  ALWAYS_FREE = %w[updated_at].freeze

  included do
    validate :fiscal_year_must_be_open
    before_destroy :fiscal_year_must_be_open_for_destroy, prepend: true
  end

  # L'exercice clôturé qui contient la pièce, s'il y en a un.
  def closed_fiscal_year
    return @closed_fiscal_year if defined?(@closed_fiscal_year)
    @closed_fiscal_year = FiscalYear.closed_covering(fiscal_structure_id, fiscal_date)
  end

  def fiscal_locked? = closed_fiscal_year.present?

  def reload(*)
    remove_instance_variable(:@closed_fiscal_year) if defined?(@closed_fiscal_year)
    super
  end

  def remove_document!(attachment_id)
    if (year = closed_fiscal_year)
      add_fiscal_year_error(year)
      raise ActiveRecord::RecordInvalid, self
    end
    super
  end

  def fiscal_structure_id = structure_id
  def fiscal_structure_id_was = structure_id_in_database
  def fiscal_payment_dates = []
  def fiscal_lines_touched? = false

  private

  def fiscal_year_must_be_open
    if new_record? || fiscal_locked_change?
      positions = [ [ fiscal_structure_id, fiscal_date ] ]
      positions << [ fiscal_structure_id_was, fiscal_date_was ] if persisted?
      positions.uniq.each do |structure_id, date|
        year = FiscalYear.closed_covering(structure_id, date)
        next unless year
        add_fiscal_year_error(year)
        break
      end
    end
    fiscal_payment_dates.compact.each do |date|
      year = FiscalYear.closed_covering(fiscal_structure_id, date)
      next unless year
      errors.add(:base, :fiscal_year_closed_payment, label: year.label, structure: year.structure.name)
      break
    end
  end

  def fiscal_year_must_be_open_for_destroy
    return if destroyed_by_association
    year = FiscalYear.closed_covering(fiscal_structure_id_was, fiscal_date_was)
    return unless year
    add_fiscal_year_error(year)
    throw :abort
  end

  # Le geste touche-t-il autre chose que les champs libres ? Entrer dans les
  # comptes (recevoir un numéro) n'est jamais libre.
  def fiscal_locked_change?
    touched = changes_to_save.keys - ALWAYS_FREE - fiscal_free_attributes
    touched.any? || fiscal_lines_touched? || fiscal_entering_register?
  end

  def fiscal_entering_register?
    respond_to?(:in_register?) && respond_to?(:piece_number) && piece_number.nil? && in_register?
  end

  def add_fiscal_year_error(year)
    errors.add(:base, :fiscal_year_closed, label: year.label, structure: year.structure.name)
  end
end
