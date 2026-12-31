# Rapprochement « parfait » (2026-10-20) — ce que l'écran en deux volets dit d'une
# proposition : quand la pièce date-t-elle par rapport au mouvement, et quel indice
# porte un mouvement dans la file.
module AdministratioReconciliationHelper
  # « 2 jours avant le mouvement », « 10 mois avant le mouvement », « le même jour ».
  def reconciliation_gap(record_date, transaction_date)
    return nil unless record_date && transaction_date

    days = (transaction_date - record_date).to_i
    return t("administratio.reconciliation.ecart.meme_jour") if days.zero?

    direction = days.positive? ? "avant" : "apres"
    n = days.abs
    if n < 45
      t("administratio.reconciliation.ecart.#{direction}", count: n)
    elsif n < 365
      t("administratio.reconciliation.ecart.mois_#{direction}", count: (n / 30.4).round)
    else
      t("administratio.reconciliation.ecart.an_#{direction}", count: n / 365)
    end
  end

  # L'indice d'un mouvement dans la file : [libellé, ton] où ton ∈ sur/piste/faible/aucune.
  def reconciliation_index(engine, tx)
    proposals = engine.for_record(tx)
    return [ t("administratio.reconciliation.deux_volets.indice.sur"), :sur ] if engine.obvious_match(tx)&.on_dark?

    tracks = proposals.reject(&:weak?).size
    if tracks.positive?
      [ t("administratio.reconciliation.deux_volets.indice.pistes", count: tracks), :piste ]
    elsif proposals.any?
      [ t("administratio.reconciliation.deux_volets.indice.faibles"), :faible ]
    else
      [ t("administratio.reconciliation.deux_volets.indice.aucune"), :aucune ]
    end
  end

  RECONCILIATION_TONES = {
    sur: "bg-feuille-100 text-feuille-800",
    piste: "bg-humus-100 text-humus-800",
    faible: "bg-loam-100 text-loam-600",
    aucune: "bg-loam-100 text-loam-500"
  }.freeze

  def reconciliation_tone(tone) = RECONCILIATION_TONES.fetch(tone)

  # L'action d'une proposition : chemin + paramètres du bouton.
  def reconciliation_action(tx, proposal)
    case proposal.kind
    when :km then [ reconcile_km_administratio_transaction_path(tx), { claim_id: proposal.record.id },
                    t("administratio.reconciliation.deux_volets.payer_rapprocher") ]
    when :payment then [ reconcile_registration_administratio_transaction_path(tx), { payment_id: proposal.record.id },
                         t("administratio.reconciliation.deux_volets.encaisser_rapprocher") ]
    when :inscription then [ reconcile_registration_administratio_transaction_path(tx), { participant_id: proposal.record.id },
                             t("administratio.reconciliation.deux_volets.encaisser_rapprocher") ]
    else [ reconcile_administratio_transaction_path(tx),
           { document_type: proposal.document_type, document_id: proposal.record.id },
           t("administratio.reconciliation.deux_volets.rapprocher") ]
    end
  end

  # Le lien vers la pièce (dépense, recette, ou la page TVA du trimestre déclaré).
  def reconciliation_record_link(record)
    case record
    when Expense then administratio_expense_path(record)
    when Revenue then administratio_revenue_path(record)
    when VatDeclaration then administratio_vat_path(quarter: record.period.key, structure_id: record.structure_id)
    end
  end
end
