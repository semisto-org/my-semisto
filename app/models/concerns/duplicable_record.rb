# Administratio — DUPLIQUER une dépense ou une recette (2026-10-22, demande de
# Michael) : la copie reprend ce qui se répète d'une pièce à l'autre (libellé,
# fournisseur ou client, structure, pôle(s), catégorie, taux, lignes multi-taux et
# projets de la ventilation…) et laisse ce qui n'appartient qu'à l'original :
# les MONTANTS (Michael, 2026-10-22 : « je préfère qu'ils restent vides »), le
# numéro de pièce (la copie reçoit le sien en entrant dans les
# comptes), date, justificatifs, état de paiement et rapprochement bancaire,
# liens d'import (Billit, Stripe, vente shop, Semisto Experience).
#
# `duplicata` rend une pièce NON enregistrée, à poser dans le formulaire de
# création : rien n'est écrit tant que la personne n'a pas validé. Ses montants
# sont mis à nil (les colonnes valent 0 par défaut) pour que les champs s'ouvrent
# VIDES ; un champ laissé vide repart à 0 par les setters `*_euros=`.
#
# L'inclusion attend `DUPLICATED_ATTRIBUTES` (colonnes copiées telles quelles) et
# `duplicata_defaults` (date du jour, statut de départ).
module DuplicableRecord
  extend ActiveSupport::Concern

  AMOUNT_ATTRIBUTES     = %w[amount_excl_vat_cents vat_cents total_incl_vat_cents].freeze
  LINE_ATTRIBUTES       = %w[label vat_rate].freeze
  ALLOCATION_ATTRIBUTES = %w[project_id note].freeze

  def duplicata
    copy = hub.public_send(self.class.model_name.plural).new(
      attributes.slice(*self.class::DUPLICATED_ATTRIBUTES).merge(duplicata_defaults)
    )
    (AMOUNT_ATTRIBUTES + duplicata_extra_amounts).each { |attr| copy[attr] = nil }
    copy.notes = notes.body.to_html if notes.present?
    lines.each { |line| copy.lines.build(line.attributes.slice(*LINE_ATTRIBUTES).merge("amount_excl_vat_cents" => nil, "vat_cents" => nil)) }
    allocations.each { |a| copy.allocations.build(a.attributes.slice(*ALLOCATION_ATTRIBUTES).merge("amount_cents" => nil)) }
    copy
  end

  private

  def duplicata_extra_amounts = []
end
