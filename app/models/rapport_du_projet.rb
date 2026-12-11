# v2 : l'onglet « Reporting » d'un projet (`ReportingController#show` en v1),
# pour l'app React. En LECTURE : la saisie de temps ouvre « Mes heures » réglé
# sur le projet, et le rapport d'un projet de design a son propre écran
# (`RapportDesignDuProjet`). La page v1 redirige ici (`RedirectionReact`).
#
# La porte est celle de l'écran v1 : `Project.readable_in_hub` (tout membre du
# hub lit le reporting d'un projet, sauf la corbeille, les gabarits et les
# sessions Academy dont il n'est pas), cherchée dans l'un de MES hubs, puisque
# la couche perso de la v2 n'a pas de hub courant.
#
# Les chiffres sont ceux de l'écran, calculés de la même façon :
#   · les heures des pointages actifs du projet : le total, le facturable dans
#     le forfait, le hors forfait (facturable aussi, #1242), le bénévole ;
#   · les recettes et dépenses de la compta (`Reports::ProjectFinances`), sauf
#     sur un projet de design, dont la v1 tait ces deux tuiles au profit de son
#     propre rapport (C2) ;
#   · sur une session Academy, les inscrits, l'encaissé, les adhésions ASBL et
#     les places par catégorie.
class RapportDuProjet
  def self.trouver(user, id)
    projet = Project.where(hub_id: user.memberships.select(:hub_id)).find_by(id: id)
    return nil unless projet

    Project.readable_in_hub(user, projet.hub).find_by(id: projet.id)
  end

  attr_reader :projet

  def initialize(user, projet)
    @user = user
    @projet = projet
  end

  def as_json(*)
    {
      projet: {
        id: projet.id, name: projet.name, hub_id: projet.hub_id,
        kind: I18n.t("enums.project_kind.#{projet.kind}", default: projet.kind),
        pole: pole(projet.pole),
        archived: projet.status == "archived",
        design: projet.design?,
        academy: projet.academy?
      },
      onglets: onglets,
      heures: heures,
      finances: projet.design? ? nil : Reports::ProjectFinances.totals(projet),
      academy: projet.academy? ? academy : nil,
      pointages: pointages.map { |r| pointage(r) },
      suivi_du_temps: projet.time_tracking_enabled?
    }
  end

  private

  def aides = ApplicationController.helpers

  def pointages
    @pointages ||= projet.recordings.where(recordable_type: "Timesheet").active
                         .preload(recordable: :user).order(created_at: :desc).to_a
  end

  def heures
    feuilles = pointages.map(&:recordable)
    total = feuilles.sum { |t| t.hours.to_f }
    facturables = feuilles.select(&:billable).sum { |t| t.hours.to_f }
    hors_forfait = feuilles.select(&:beyond_package).sum { |t| t.hours.to_f }
    {
      total: total.round(2),
      dans_le_forfait: (facturables - hors_forfait).round(2),
      hors_forfait: hors_forfait.round(2),
      benevoles: (total - facturables).round(2)
    }
  end

  def pointage(recording)
    t = recording.recordable
    {
      id: recording.id,
      personne: t.user&.display_name,
      date: t.worked_on&.iso8601,
      description: t.description.presence,
      heures: t.hours.to_f,
      nature: t.billable ? (t.beyond_package ? "hors_forfait" : "facturable") : "benevole"
    }
  end

  def academy
    participants = projet.recordings.where(recordable_type: "Participant").active.preload(:recordable).map(&:recordable)
    categories = projet.recordings.where(recordable_type: "ParticipantCategory").active.preload(:recordable).map(&:recordable)
    ids = participants.map(&:id)
    {
      participants: participants.size,
      encaisse_cents: Payment.where(participant_id: ids, status: "paid").sum(:amount_cents),
      adhesions: MembershipFee.where(participant_id: ids, source: "offered_activity", status: "paid").count,
      categories: categories.map { |c| { label: c.label, prises: c.spots_taken, quota: c.quota } }
    }
  end

  # Les onglets React voisins (mêmes conditions que la barre de l'accueil v2).
  def onglets
    outils = projet.tab_tools(projet.hub).includes(:root_recording).to_a
    a = ->(kind) { outils.any? { |t| t.kind == kind && t.root_recording&.status == "active" } }
    { messages: a.call("message_board"), taches: a.call("todoset"), documents: a.call("vault") }
  end

  def pole(pole)
    return nil unless pole&.enabled?

    { key: pole.canonical_key.presence || "pole-#{pole.id}", label: pole.label, color: aides.pole_color_of(pole) }
  end
end
