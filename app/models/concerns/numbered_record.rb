# Administratio — le NUMÉRO DE PIÈCE d'une dépense ou d'une recette (audit
# comptable 2026-10-20, priorité 1). La comptabilité simplifiée d'une ASBL tient
# un journal chronologique de pièces numérotées : la pièce reçoit son numéro en
# ENTRANT dans les comptes (une dépense prévue, une recette brouillon n'en ont
# pas encore), un numéro continu par structure et par année de sa date, que le
# compteur `RecordSequence` ne redonne jamais.
#
# Le numéro est l'ordre d'enregistrement : corriger la date d'une pièce ne la
# renumérote pas. La changer de structure, si : chaque ASBL a sa propre suite —
# l'ancien numéro devient un trou que le journal explique.
#
# L'inclusion attend `record_kind` (« expense » / « revenue »), `record_date` et
# `in_register?`.
module NumberedRecord
  extend ActiveSupport::Concern

  PREFIXES = { "expense" => "D", "revenue" => "R" }.freeze

  included do
    before_save :assign_record_number
    scope :numbered, -> { where.not(piece_number: nil) }
  end

  class_methods do
    # Le numéro de pièce tel qu'on le lit (« R-2026-0107 »), recalculé en SQL pour
    # que la recherche des listes le trouve, en entier ou en partie (« 2026-01 »).
    # Même format que `piece_reference` ; NULL tant que la pièce n'est pas numérotée.
    def record_reference_sql
      prefix = connection.quote(PREFIXES.fetch(model_name.singular))
      "(#{prefix} || '-' || #{table_name}.piece_year || '-' || lpad(#{table_name}.piece_number::text, 4, '0'))"
    end
  end

  # « D-2026-0042 » — nil tant que la pièce n'est pas entrée dans les comptes.
  def piece_reference
    return if piece_number.nil?
    format("%s-%d-%04d", PREFIXES.fetch(record_kind), piece_year, piece_number)
  end

  def numbered? = piece_number.present?

  # Une pièce numérotée est dans le journal : sa suppression demande un motif.
  def deletion_reason_required? = numbered?

  private

  def assign_record_number
    if numbered? && will_save_change_to_structure_id? && !new_record?
      self.piece_number = nil
      self.piece_year = nil
    end
    return if numbered? || !in_register? || structure_id.nil?
    year = (record_date || Date.current).year
    self.piece_year = year
    self.piece_number = RecordSequence.next_number!(structure_id: structure_id, kind: record_kind, year: year)
  end
end
