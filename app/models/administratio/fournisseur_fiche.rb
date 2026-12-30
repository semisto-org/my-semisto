# v2 : un fournisseur dans le TIROIR du répertoire (v1
# `administratio/suppliers/tiroir`) : ses chiffres sur l'exercice choisi, sa
# fiche de facturation (ce que lit une facture), ses dernières pièces et le
# lien vers sa page complète. Lecture pure, quelques requêtes en tout.
#
# 2026-12-10 : le tiroir reçoit aussi tout ce que montrait la page v1 d'un
# fournisseur (`suppliers#show`, désormais redirigée) : la ventilation par année
# (ou par trimestre quand un exercice est choisi), par pôle et par catégorie, ses
# mouvements bancaires (à rapprocher, rapprochés) et la liste de ses pièces (100
# de chaque sorte, comme la page, avec le total et le lien vers la liste).
class Administratio::FournisseurFiche
  PIECES = Administratio::BaseController::PER_PAGE_PIECES
  # Comme la page v1 : 6 catégories, 20 mouvements par colonne.
  CATEGORIES = 6
  MOUVEMENTS = 20
  CHEMINS = Rails.application.routes.url_helpers
  DEPENSES_V2 = "/app/administration/expenses".freeze
  RECETTES_V2 = "/app/administration/revenues".freeze

  def initialize(fournisseur)
    @f = fournisseur
  end

  def as_json(*)
    f = @f
    c = f.contact
    role = if f.fournisseur? && f.client? then "les_deux" elsif f.client? then "client" else "fournisseur" end
    {
      contact_id: c&.id,
      nom: f.nom,
      role: { cle: role, libelle: I18n.t("administratio.fournisseurs.role.#{role}") },
      premiere_piece: f.premiere_piece&.iso8601,
      derniere_piece: f.derniere_piece&.iso8601,
      chiffres: {
        depenses_ttc: f.depenses_ttc, depenses_ht: f.depenses_ht, depenses_nb: f.depenses_nb,
        recettes_ttc: f.recettes_ttc, recettes_ht: f.recettes_ht, recettes_nb: f.recettes_nb,
        # Toutes périodes : ce qui reste dû aujourd'hui (comme la v1).
        a_payer: f.a_payer_cents, a_payer_nb: f.a_payer.count, a_encaisser: f.a_encaisser_cents,
        sans_justificatif: f.sans_justificatif_nb
      },
      facturation: c && facturation(c),
      # Les valeurs de la fiche de facturation, pour le formulaire « Modifier ».
      contact: c && { kind: c.kind, **Administratio::SuppliersController::CHAMPS_CONTACT.index_with { |k| c.public_send(k) } },
      pieces: pieces,
      pieces_total: { depenses: f.depenses_nb, recettes: f.recettes_nb },
      par_periode: par_periode,
      repartition: { par_pole: par_pole, par_categorie: par_categorie },
      mouvements: { a_rapprocher: mouvements(f.mouvements_a_rapprocher), rapproches: mouvements(f.mouvements_rapproches) },
      annees: f.annees,
      liens: {
        page: (c && Administratio::LiensReact.contact(c.id)),
        depenses: Administratio::LiensReact.vers("expenses", q: f.nom, structure_id: f.structure&.id, fiscal_year: f.annee || "tous"),
        recettes: Administratio::LiensReact.vers("revenues", q: f.nom, structure_id: f.structure&.id, fiscal_year: f.annee || "tous"),
        # Les indicateurs « Aujourd'hui » portent sur toutes les périodes : leurs listes aussi.
        a_payer: Administratio::LiensReact.vers("expenses", q: f.nom, structure_id: f.structure&.id, fiscal_year: "tous", status: "ready_for_payment"),
        sans_justificatif: Administratio::LiensReact.vers("expenses", q: f.nom, structure_id: f.structure&.id, fiscal_year: "tous", receipt: "manquant")
      }
    }
  end

  private

  def facturation(c)
    {
      vat_number: c.vat_number.presence,
      email: c.email.presence,
      phone: c.phone.presence,
      adresse: [ c.street, [ c.postal_code, c.city ].compact_blank.join(" "), c.country ].compact_blank.join(", ").presence
    }
  end

  # Par année, ou par trimestre quand un exercice est choisi (la clé de la ligne
  # est alors « T1 »…). La ligne « total » n'existe que s'il y a plusieurs lignes.
  def par_periode
    lignes = @f.par_periode.map do |r|
      { periode: r.annee.to_s, annee: (r.annee if r.annee.is_a?(Integer)),
        depenses_ht: r.depenses_ht, depenses_tva: r.depenses_tva, depenses_ttc: r.depenses_ttc, depenses_nb: r.depenses_nb,
        recettes_ttc: r.recettes_ttc, recettes_nb: r.recettes_nb }
    end
    { mode: (@f.annee ? "trimestre" : "annee"), annee: @f.annee, lignes: lignes,
      total: (lignes.size > 1 ? { depenses_ht: @f.depenses_ht, depenses_tva: lignes.sum { _1[:depenses_tva] }, depenses_ttc: @f.depenses_ttc,
                                  recettes_ttc: @f.recettes_ttc, pieces: @f.depenses_nb + @f.recettes_nb } : nil) }
  end

  # HTVA ; une pièce sans pôle forme sa propre part (libellé « Sans pôle »).
  def par_pole
    @f.par_pole.map do |pole, cents, nb|
      { pole_id: pole&.id, libelle: pole&.label || I18n.t("administratio.liste.sans_pole"), couleur: DashboardHelper::POLE_HEX[pole&.canonical_key] || "#5b5781",
        cents: cents, nb: nb }
    end
  end

  def par_categorie
    @f.par_categorie.first(CATEGORIES).map do |categorie, cents, nb|
      { libelle: categorie.presence || I18n.t("administratio.fournisseurs.page.sans_categorie"), cents: cents, nb: nb }
    end
  end

  # Les mouvements bancaires : le total, les 20 premiers, et pour chacun la pièce
  # d'écran de rapprochement (Rapprochement v2).
  def mouvements(transactions)
    {
      total: transactions.size,
      lignes: transactions.first(MOUVEMENTS).map do |tx|
        { id: tx.id, date: tx.date&.iso8601, contrepartie: tx.counterpart.presence, libelle: tx.memo.presence, compte: tx.cash_account&.name,
          montant_cents: tx.amount_cents, url: Administratio::LiensReact.rapprochement(record: tx.id, fiscal_year: "tous", structure_id: @f.structure&.id) }
      end
    }
  end

  # Les pièces, dépenses et recettes mêlées, la plus récente d'abord.
  # Une dépense et une recette s'ouvrent dans le tiroir de leur liste.
  def pieces
    depenses = @f.depenses.recent.limit(PIECES).to_a
    recettes = @f.recettes.recent.limit(PIECES).to_a
    (depenses + recettes)
      .sort_by { |p| p.is_a?(Expense) ? (p.invoice_date || p.created_at.to_date) : (p.date || p.created_at.to_date) }
      .reverse.first(2 * PIECES).map do |p|
        depense = p.is_a?(Expense)
        {
          type: depense ? "depense" : "recette",
          id: p.id,
          date: (depense ? p.invoice_date : p.date)&.iso8601,
          libelle: p.name.presence,
          montant_cents: p.total_incl_vat_cents.to_i,
          url: depense ? Administratio::LiensReact.depense(p.id) : Administratio::LiensReact.recette(p.id)
        }
      end
  end
end
