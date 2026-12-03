# v2 : le répertoire des FOURNISSEURS d'Administratif en React
# (`/app/administratif/fournisseurs`), tel que l'écran v1
# `Administratio::SuppliersController#index` le compose : une ligne par
# contrepartie (un contact du hub, ou un nom tapé sur des dépenses), les mêmes
# filtres (recherche, rôles, tri par colonne), les totaux du pied sur tout le
# filtre, et les colonnes choisies par la personne (`Administratio::TableColumns`).
# Lecture pure.
#
# La période est l'exercice que l'écran envoie (`AccueilVue#exercice_periode` :
# l'exercice propre de la structure choisie, sinon l'année civile ; aucun filtre
# de date pour « tous les exercices »).
#
# Le calcul est celui de la v1 (`AdministratioFournisseur.repertoire`) : quelques
# requêtes pour toute la liste, jamais une par rangée. Au-delà de PLAFOND lignes,
# la liste s'arrête et le dit ; les totaux portent toujours sur tout le filtre.
class Administratio::FournisseursVue
  PLAFOND = 5_000
  # Réglable pour les tests ; PLAFOND en production.
  class_attribute :plafond, default: PLAFOND
  TABLE = "suppliers".freeze
  CHEMINS = Rails.application.routes.url_helpers

  attr_reader :hub, :user, :structure, :periode, :params

  def initialize(hub:, user:, structure:, periode:, params:)
    @hub, @user, @structure, @periode, @params = hub, user, structure, periode, params
  end

  def as_json(*)
    toutes = lignes
    {
      filtres: filtres_json,
      colonnes: Administratio::DepensesVue.colonnes_json(Administratio::TableColumns.for(user, TABLE), TABLE),
      lignes: toutes.first(plafond).map { |l| ligne(l) },
      total: toutes.size,
      plafond: plafond,
      tronque: toutes.size > plafond,
      totaux: { depenses: toutes.sum(&:depenses_ht), recettes: toutes.sum(&:recettes_ht), a_payer: toutes.sum(&:a_payer) },
      aucun: toutes.empty? && !hub.expenses.exists? && !hub.revenues.where.not(contact_id: nil).exists?
    }
  end

  # ── Filtres (ceux de la v1, mêmes noms de paramètres) ────────────────────

  def requete = params[:q].to_s.strip.presence
  def roles = Array(params[:roles]).map(&:to_s) & AdministratioFournisseur::ROLES
  def tri = params[:tri].presence_in(AdministratioFournisseur::TRIS.keys)
  def sens = tri && params[:sens] == "asc" ? "asc" : "desc"

  private

  def lignes
    @lignes ||= AdministratioFournisseur.repertoire(hub, structure: structure, periode: periode, q: requete, roles: roles, tri: tri, sens: sens)
  end

  def filtres_json
    {
      q: requete,
      roles: roles,
      tri: tri,
      sens: (sens if tri),
      actifs: requete.present? || roles.any?,
      options: {
        roles: AdministratioFournisseur::ROLES.map { |r| { cle: r, libelle: I18n.t("administratio.fournisseurs.role.#{r}") } },
        tris: AdministratioFournisseur::TRIS.keys.map { |t| { cle: t, libelle: I18n.t("administratio.fournisseurs.colonnes.#{t}") } }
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
      depenses_nb: l.depenses_nb,
      recettes: l.recettes_ht,
      recettes_nb: l.recettes_nb,
      a_payer: l.a_payer,
      derniere: l.derniere&.iso8601,
      membre: l.cotisation && { etat: l.cotisation, jusquau: l.cotisation_jusquau&.iso8601 },
      semos: l.semos_cents,
      vat_number: c&.vat_number.presence,
      email: c&.email.presence,
      city: c&.city.presence,
      page: c ? CHEMINS.administratio_fournisseur_path(c) : CHEMINS.par_nom_administratio_fournisseurs_path(nom: l.nom)
    }
  end
end
