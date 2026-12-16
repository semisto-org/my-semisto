# Rapprochement « parfait » (2026-10-20) — ce que l'écran en deux volets dit d'une
# proposition : quand la pièce date-t-elle par rapport au mouvement, et quel indice
# porte un mouvement dans la file.
module AdministratioRapprochementHelper
  # « 2 jours avant le mouvement », « 10 mois avant le mouvement », « le même jour ».
  def rapprochement_ecart(date_piece, date_mouvement)
    return nil unless date_piece && date_mouvement

    jours = (date_mouvement - date_piece).to_i
    return t("administratio.reconciliation.ecart.meme_jour") if jours.zero?

    sens = jours.positive? ? "avant" : "apres"
    n = jours.abs
    if n < 45
      t("administratio.reconciliation.ecart.#{sens}", count: n)
    elsif n < 365
      t("administratio.reconciliation.ecart.mois_#{sens}", count: (n / 30.4).round)
    else
      t("administratio.reconciliation.ecart.an_#{sens}", count: n / 365)
    end
  end

  # L'indice d'un mouvement dans la file : [libellé, ton] où ton ∈ sur/piste/faible/aucune.
  def rapprochement_indice(moteur, tx)
    propositions = moteur.pour(tx)
    return [ t("administratio.reconciliation.deux_volets.indice.sur"), :sur ] if moteur.evidente(tx)&.sur?

    pistes = propositions.reject(&:faible?).size
    if pistes.positive?
      [ t("administratio.reconciliation.deux_volets.indice.pistes", count: pistes), :piste ]
    elsif propositions.any?
      [ t("administratio.reconciliation.deux_volets.indice.faibles"), :faible ]
    else
      [ t("administratio.reconciliation.deux_volets.indice.aucune"), :aucune ]
    end
  end

  RAPPROCHEMENT_TONS = {
    sur: "bg-feuille-100 text-feuille-800",
    piste: "bg-humus-100 text-humus-800",
    faible: "bg-loam-100 text-loam-600",
    aucune: "bg-loam-100 text-loam-500"
  }.freeze

  def rapprochement_ton(ton) = RAPPROCHEMENT_TONS.fetch(ton)

  # L'action d'une proposition : chemin + paramètres du bouton.
  def rapprochement_action(tx, proposition)
    case proposition.kind
    when :km then [ reconcile_km_administratio_transaction_path(tx), { claim_id: proposition.record.id },
                    t("administratio.reconciliation.deux_volets.payer_rapprocher") ]
    when :payment then [ reconcile_inscription_administratio_transaction_path(tx), { payment_id: proposition.record.id },
                         t("administratio.reconciliation.deux_volets.encaisser_rapprocher") ]
    when :inscription then [ reconcile_inscription_administratio_transaction_path(tx), { participant_id: proposition.record.id },
                             t("administratio.reconciliation.deux_volets.encaisser_rapprocher") ]
    else [ reconcile_administratio_transaction_path(tx),
           { document_type: proposition.document_type, document_id: proposition.record.id },
           t("administratio.reconciliation.deux_volets.rapprocher") ]
    end
  end

  # Le lien vers la pièce (dépense, recette, ou la page TVA du trimestre déclaré).
  def rapprochement_lien_piece(record)
    case record
    when Expense then administratio_expense_path(record)
    when Revenue then administratio_revenue_path(record)
    when VatDeclaration then administratio_tva_path(quarter: record.period.key, structure_id: record.structure_id)
    end
  end
end
