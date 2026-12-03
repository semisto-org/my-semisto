# v2 : un fournisseur dans le TIROIR du répertoire (v1
# `administratio/suppliers/tiroir`) : ses chiffres sur l'exercice choisi, sa
# fiche de facturation (ce que lit une facture), ses dernières pièces et le
# lien vers sa page complète. Lecture pure, quelques requêtes en tout.
class Administratio::FournisseurFiche
  PIECES = Administratio::SuppliersController::PIECES_TIROIR
  CHEMINS = Rails.application.routes.url_helpers
  DEPENSES_V2 = "/app/administratif/depenses".freeze
  RECETTES_V2 = "/app/administratif/recettes".freeze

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
        depenses_ttc: f.depenses_ttc, depenses_nb: f.depenses_nb,
        recettes_ttc: f.recettes_ttc, recettes_nb: f.recettes_nb,
        # Toutes périodes : ce qui reste dû aujourd'hui (comme la v1).
        a_payer: f.a_payer_cents, a_encaisser: f.a_encaisser_cents,
        sans_justificatif: f.sans_justificatif_nb
      },
      facturation: c && facturation(c),
      # Les valeurs de la fiche de facturation, pour le formulaire « Modifier ».
      contact: c && { kind: c.kind, **Administratio::SuppliersController::CHAMPS_CONTACT.index_with { |k| c.public_send(k) } },
      pieces: pieces,
      liens: { page: c ? CHEMINS.administratio_fournisseur_path(c) : CHEMINS.par_nom_administratio_fournisseurs_path(nom: f.nom) }
    }
  end

  private

  def facturation(c)
    {
      vat_number: c.vat_number.presence,
      email: c.email.presence,
      adresse: [ c.street, [ c.postal_code, c.city ].compact_blank.join(" "), c.country ].compact_blank.join(", ").presence
    }
  end

  # Les dernières pièces, dépenses et recettes mêlées, la plus récente d'abord.
  # Une dépense s'ouvre dans le tiroir de la liste v2, une recette en v1.
  def pieces
    depenses = @f.depenses.recent.limit(PIECES).to_a
    recettes = @f.recettes.recent.limit(PIECES).to_a
    (depenses + recettes)
      .sort_by { |p| p.is_a?(Expense) ? (p.invoice_date || p.created_at.to_date) : (p.date || p.created_at.to_date) }
      .reverse.first(PIECES).map do |p|
        depense = p.is_a?(Expense)
        {
          type: depense ? "depense" : "recette",
          id: p.id,
          date: (depense ? p.invoice_date : p.date)&.iso8601,
          libelle: p.name.presence,
          montant_cents: p.total_incl_vat_cents.to_i,
          url: "#{depense ? DEPENSES_V2 : RECETTES_V2}?piece=#{p.id}"
        }
      end
  end
end
