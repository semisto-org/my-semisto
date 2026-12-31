# v2 : le répertoire des FOURNISSEURS d'Administratif en React
# (`/app/administration/suppliers`), tel que l'écran v1
# `Administratio::SuppliersController#index` le compose : une ligne par
# contrepartie (un contact du hub, ou un nom tapé sur des dépenses), les mêmes
# filtres (recherche, rôles, tri par colonne), les totaux du pied sur tout le
# filtre, et les colonnes choisies par la personne (`Administratio::TableColumns`).
# Lecture pure.
#
# La période est l'exercice que l'écran envoie (`HomeView#fiscal_year_period` :
# l'exercice propre de la structure choisie, sinon l'année civile ; aucun filtre
# de date pour « tous les exercices »).
#
# Le calcul est celui de la v1 (`AdministratioSupplier.repertoire`) : quelques
# requêtes pour toute la liste, jamais une par rangée. Au-delà de PLAFOND lignes,
# la liste s'arrête et le dit ; les totaux portent toujours sur tout le filtre.
class Administratio::SuppliersView
  CAP = 5_000
  # Réglable pour les tests ; PLAFOND en production.
  class_attribute :plafond, default: CAP
  TABLE = "suppliers".freeze
  PATHS = Rails.application.routes.url_helpers

  attr_reader :hub, :user, :structure, :periode, :params

  def initialize(hub:, user:, structure:, periode:, params:)
    @hub, @user, @structure, @periode, @params = hub, user, structure, periode, params
  end

  def as_json(*)
    all = lignes
    {
      filtres: filters_json,
      colonnes: Administratio::ExpensesView.columns_json(Administratio::TableColumns.for(user, TABLE), TABLE),
      lignes: all.first(plafond).map { |l| ligne(l) },
      total: all.size,
      plafond: plafond,
      truncated: all.size > plafond,
      totaux: { depenses: all.sum(&:depenses_ht), recettes: all.sum(&:recettes_ht), a_payer: all.sum(&:a_payer) },
      aucun: all.empty? && !hub.expenses.exists? && !hub.revenues.where.not(contact_id: nil).exists?
    }
  end

  # ── Filtres (ceux de la v1, mêmes noms de paramètres) ────────────────────

  def request_query = params[:q].to_s.strip.presence
  def roles = Array(params[:roles]).map(&:to_s) & AdministratioSupplier::ROLES
  def tri = params[:sort].presence_in(AdministratioSupplier::SORTS.keys)
  def direction = tri && params[:direction] == "asc" ? "asc" : "desc"

  private

  def lignes
    @rows ||= AdministratioSupplier.directory(hub, structure: structure, periode: periode, q: request_query, roles: roles, tri: tri, direction: direction)
  end

  def filters_json
    {
      q: request_query,
      roles: roles,
      tri: tri,
      direction: (direction if tri),
      actifs: request_query.present? || roles.any?,
      options: {
        roles: AdministratioSupplier::ROLES.map { |r| { cle: r, libelle: I18n.t("administratio.fournisseurs.role.#{r}") } },
        sorts: AdministratioSupplier::SORTS.keys.map { |t| { cle: t, libelle: I18n.t("administratio.fournisseurs.colonnes.#{AdministratioSupplier::SORTED_COLUMNS.fetch(t)}") } }
      }
    }
  end

  # ── Une rangée ───────────────────────────────────────────────────────────

  def ligne(l)
    c = l.contact
    {
      # La clé de la rangée et du tiroir : le contact, sinon le nom tapé.
      cle: c ? "c#{c.id}" : "n:#{l.nom}",
      contact_id: c&.id,
      name: l.nom,
      role: { cle: l.role, libelle: I18n.t("administratio.fournisseurs.role.#{l.role}") },
      pieces: l.nb,
      depenses: l.depenses_ht,
      expenses_count: l.expenses_count,
      recettes: l.recettes_ht,
      revenues_count: l.revenues_count,
      a_payer: l.a_payer,
      derniere: l.derniere&.iso8601,
      membre: l.cotisation && { etat: l.cotisation, until_date: l.membership_fee_until&.iso8601 },
      semos: l.semos_cents,
      vat_number: c&.vat_number.presence,
      email: c&.email.presence,
      city: c&.city.presence,
      page: c && Administratio::ReactLinks.contact(c.id)
    }
  end
end
