# v2 : les VOLONTAIRES d'Administratif en React (`/app/administration/volunteers`),
# tels que l'écran v1 `Administratio::VolunteersController` les compose : la
# liste nominative annuelle des défraiements (une ligne par personne, notes de
# frais km et forfaits), confrontée au barème légal de l'année
# (`VolunteeringScale`), et la fiche d'une personne pour le tiroir.
#
# Même calcul que la v1 (`YearlyVolunteering`), même visibilité : un admin du
# hub voit tout le monde ; un membre ne voit que ses propres notes et forfaits.
# Lecture pure.
class Administratio::VolunteersView
  TABLE = "volunteers".freeze

  attr_reader :hub, :user, :structure, :annee, :admin

  def initialize(hub:, user:, structure:, annee:)
    @hub, @user, @structure, @annee = hub, user, structure, annee
    @admin = hub.memberships.exists?(user_id: user.id, role: "admin")
  end

  def liste
    @selected_list ||= YearlyVolunteering.new(hub, annee, structure: structure,
                                                 claims: MileageClaim.visible_to(user, hub),
                                                 allowances: admin ? hub.volunteer_allowances : hub.volunteer_allowances.where(user: user))
  end

  def as_json(*)
    rows = liste.rows
    {
      annee: annee,
      sous_titre: t("subtitle", year: annee),
      bareme: bareme,
      obligations: %i[list proof inform no_slip].map { |key| t("obligations.#{key}") },
      totaux: {
        personnes: rows.size, km: nombre(liste.total_kilometers), montant_cents: liste.total_cents,
        forfait_cents: rows.sum(&:forfait_cents), paiements: rows.sum { |r| r.payments.size }
      },
      colonnes: Administratio::ExpensesView.columns_json(Administratio::TableColumns.for(user, TABLE), TABLE),
      lignes: rows.map { |row| ligne(row) },
      vide: rows.empty? ? t("empty", year: annee) : nil,
      csv: Rails.application.routes.url_helpers.administratio_volunteers_path(format: :csv, structure_id: structure&.id, exercice: annee),
      gestes: { ajouter: admin },
      formulaire: admin ? formulaire : nil
    }
  end

  # Une personne de la liste (sa clé `user-12` ou `ext-…`), ou nil si elle n'y
  # est pas pour celui qui regarde.
  def fiche(key)
    row = liste.rows.find { |r| r.key == key.to_s } or return nil
    {
      cle: row.key, nom: row.name, email: row.email.presence, annee: annee,
      faits: { km: nombre(row.kilometers), montant_cents: row.amount_cents, forfait_cents: row.forfait? ? row.forfait_cents : nil, paiements: row.payments.size },
      controles: controles(row),
      paiements: row.payments.map { |p| paiement(p) }
    }
  end

  private

  def bareme
    flat_rate = VolunteeringScale.forfait(annee)
    period = VolunteeringScale.car_km_period
    {
      km_voiture: VolunteeringScale.km_voiture&.to_s("F"),
      km_voiture_du: period&.first&.iso8601, km_voiture_au: period&.last&.iso8601,
      taux_hub_cents: hub.mileage_rate_cents,
      taux_hub_au_dessus: VolunteeringScale.rate_above?(hub.mileage_rate_cents),
      forfait: flat_rate && {
        jour_cents: (flat_rate[:jour] * 100).to_i, an_cents: (flat_rate[:an] * 100).to_i,
        an_majore_cents: (flat_rate[:an_majore] * 100).to_i, velo: flat_rate[:velo]&.to_s("F")
      },
      forfait_inconnu: flat_rate ? nil : t("bareme.forfait_unknown", year: annee),
      km_cumul_max: VolunteeringScale::MAX_RUNNING_KM,
      cumul: t("bareme.cumul", km: ActiveSupport::NumberHelper.number_to_delimited(VolunteeringScale::MAX_RUNNING_KM, delimiter: " "))
    }
  end

  # Le formulaire « Enregistrer un défraiement forfaitaire » (admins) : les
  # membres du hub, les structures, la structure proposée.
  def formulaire
    structures = hub.structures.ordered.to_a
    {
      membres: hub.users.order(:first_name, :last_name).map { |u| { id: u.id, nom: u.full_name } },
      structures: structures.map { |s| { id: s.id, nom: s.name } },
      structure_id: (structure || Structure.default_for(hub))&.id,
      jour_cents: VolunteeringScale.forfait(annee) && (VolunteeringScale.forfait(annee)[:jour] * 100).to_i
    }
  end

  def ligne(row)
    {
      cle: row.key, nom: row.name, email: row.email.presence, paiements: row.payments.size,
      forfait_cents: row.forfait? ? row.forfait_cents : nil, km: nombre(row.kilometers), montant_cents: row.amount_cents,
      controles: controles(row)
    }
  end

  # Les contrôles de la v1 (`_controle`) : tarif, plafond annuel, cumul.
  def controles(row)
    km = ActiveSupport::NumberHelper.number_to_delimited(VolunteeringScale::MAX_RUNNING_KM, delimiter: " ")
    list = []
    list << { cle: "tarif", libelle: t("over_rate"), ton: "alerte" } if row.over_rate?
    list << { cle: "plafond_annuel", libelle: t("over_year"), ton: "alerte" } if row.over_flat_rate_year?
    if row.cumul_violation?
      list << { cle: "cumul", libelle: t("cumul_violation", km: km), ton: "alerte" }
    elsif row.over_km?
      list << { cle: "km", libelle: t("over_km", km: km), ton: "attention" }
    end
    list << { cle: "ok", libelle: t("ok"), ton: "ok" } if list.empty?
    list
  end

  def paiement(p)
    a = p.allowance
    {
      date: p.date.iso8601, reference: p.reference, regime: p.regime,
      jours: p.days, km: p.kilometers && nombre(p.kilometers), taux_cents: p.rate_cents, montant_cents: p.amount_cents,
      au_dessus: p.over_rate, objet: a&.purpose.presence, categorie_speciale: a ? a.special_category : nil,
      forfait_id: a&.id,
      retirable: a ? (admin && !a.paid_or_reconciled?) : false
    }
  end

  # Un nombre de kilomètres sans « .0 » inutile.
  def nombre(value)
    v = value.to_d
    v.frac.zero? ? v.to_i : v.to_f
  end

  def t(key, **args) = I18n.t("administratio.volunteers.#{key}", **args)
end
