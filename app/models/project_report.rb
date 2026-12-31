# v2 : l'onglet « Reporting » d'un projet (`ReportingController#show` en v1),
# pour l'app React. En LECTURE : la saisie de temps ouvre « Mes heures » réglé
# sur le projet, et le rapport d'un projet de design a son propre écran
# (`ProjectDesignReport`). La page v1 redirige ici (`ReactRedirect`).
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
class ProjectReport
  def self.find(user, id)
    project = Project.where(hub_id: user.memberships.select(:hub_id)).find_by(id: id)
    return nil unless project

    Project.readable_in_hub(user, project.hub).find_by(id: project.id)
  end

  attr_reader :project

  def initialize(user, project)
    @user = user
    @project = project
  end

  def as_json(*)
    {
      project: {
        id: project.id, name: project.name, hub_id: project.hub_id,
        kind: I18n.t("enums.project_kind.#{project.kind}", default: project.kind),
        pole: pole(project.pole),
        archived: project.status == "archived",
        design: project.design?,
        academy: project.academy?
      },
      tabs: tabs,
      hours: hours,
      finances: project.design? ? nil : Reports::ProjectFinances.totals(project),
      academy: project.academy? ? academy : nil,
      clockings: clockings.map { |r| clocking(r) },
      time_tracking: project.time_tracking_enabled?
    }
  end

  private

  def helps = ApplicationController.helpers

  def clockings
    @clockings ||= project.recordings.where(recordable_type: "Timesheet").active
                         .preload(recordable: :user).order(created_at: :desc).to_a
  end

  def hours
    sheets = clockings.map(&:recordable)
    total = sheets.sum { |t| t.hours.to_f }
    billable = sheets.select(&:billable).sum { |t| t.hours.to_f }
    beyond_package = sheets.select(&:beyond_package).sum { |t| t.hours.to_f }
    {
      total: total.round(2),
      in_package: (billable - beyond_package).round(2),
      beyond_package: beyond_package.round(2),
      volunteers: (total - billable).round(2)
    }
  end

  def clocking(recording)
    t = recording.recordable
    {
      id: recording.id,
      person: t.user&.display_name,
      date: t.worked_on&.iso8601,
      description: t.description.presence,
      hours: t.hours.to_f,
      nature: t.billable ? (t.beyond_package ? "hors_forfait" : "facturable") : "benevole"
    }
  end

  def academy
    participants = project.recordings.where(recordable_type: "Participant").active.preload(:recordable).map(&:recordable)
    categories = project.recordings.where(recordable_type: "ParticipantCategory").active.preload(:recordable).map(&:recordable)
    ids = participants.map(&:id)
    {
      participants: participants.size,
      collected_cents: Payment.where(participant_id: ids, status: "paid").sum(:amount_cents),
      memberships: MembershipFee.where(participant_id: ids, source: "offered_activity", status: "paid").count,
      categories: categories.map { |c| { label: c.label, taken: c.spots_taken, quota: c.quota } }
    }
  end

  # Les onglets React voisins (mêmes conditions que la barre de l'accueil v2).
  def tabs
    tools = project.tab_tools(project.hub).includes(:root_recording).to_a
    a = ->(kind) { tools.any? { |t| t.kind == kind && t.root_recording&.status == "active" } }
    { messages: a.call("message_board"), tasks: a.call("todoset"), documents: a.call("vault") }
  end

  def pole(pole)
    return nil unless pole&.enabled?

    { key: pole.canonical_key.presence || "pole-#{pole.id}", label: pole.label, color: helps.pole_color_of(pole) }
  end
end
