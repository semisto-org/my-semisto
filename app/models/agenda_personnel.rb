# v2 : l'Agenda de la couche perso, tous hubs fusionnés (comme « Mes tâches »).
#
# Aucune règle de lecture n'est réécrite ici. Hub par hub, on reprend ce que lit
# l'agenda v1 (`CalendarController#index`) :
#   · la base `Recording.on_hub_calendar_for` (tout projet vivant du hub, plus la
#     vitrine Academy : les séances des sessions fermées passent sans porte) ;
#   · les projets `readable_in_hub` ∪ `academy_vitrine_in_hub` qui ont un
#     calendrier ;
#   · `active`, `not_in_cancelled_activity`, les OCCURRENCES d'une série et
#     jamais sa règle, la fenêtre « commence avant la fin, finit après le début » ;
#   · « Mon agenda » = je participe OU j'organise (ISC-1079) ;
#   · la porte : la fiche si on peut l'ouvrir, sinon la page de l'activité sur
#     le site, sinon rien (une séance de vitrine ne mène jamais à un 404).
# Les congés scolaires et les anniversaires sont des faits du hub : aucun
# filtre ne les retire. La couleur est celle du pôle (ISC-1461/1476).
class AgendaPersonnel
  SCOPES = %w[tout moi].freeze
  TRANSVERSAL = "transversal"
  MAX_JOURS = 62 # un mois affiché déborde sur deux semaines ; jamais une année d'un coup

  attr_reader :user, :debut, :fin, :scope

  def initialize(user, debut:, fin:, scope: "tout")
    @user = user
    @debut = debut
    @fin = [ fin, debut + MAX_JOURS ].min
    @scope = SCOPES.include?(scope) ? scope : "tout"
  end

  def hubs
    @hubs ||= user.memberships.includes(:hub).order(:created_at, :id).map(&:hub)
  end

  def as_json(*)
    {
      debut: debut.iso8601, fin: fin.iso8601, scope: scope, date: Date.current.iso8601,
      hubs: hubs.map { |h| { id: h.id, name: h.name } },
      poles: poles, evenements: evenements, conges: conges, anniversaires: anniversaires
    }
  end

  def evenements
    @evenements ||= hubs.flat_map { |hub| evenements_du(hub) }
                        .uniq { _1[:id] }
                        .sort_by { |e| [ e[:starts_at], e[:id] ] }
  end

  private

  def evenements_du(hub)
    projets = Project.readable_in_hub(user, hub).or(Project.academy_vitrine_in_hub(hub)).with_calendar
    coordination = Project.accessible_to(user, hub).pluck(:id).to_set
    rel = Recording.on_hub_calendar_for(user, hub).active.not_in_cancelled_activity
                   .where(recordable_type: "ScheduleEntry", bucket_id: projets.select(:id))
                   .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
                   .where("se.starts_at IS NOT NULL")
                   .where("se.recurrence_role != 'series'")
                   .where("se.starts_at <= :fin AND COALESCE(se.ends_at, se.starts_at) >= :debut",
                          fin: fin.end_of_day, debut: debut.beginning_of_day)
                   .preload(bucket: [ :pole, :training_type ], recordable: [ :organizers, :participants ])
    if scope == "moi"
      rel = rel.where(
        "EXISTS (SELECT 1 FROM schedule_entry_participants sep WHERE sep.schedule_entry_id = se.id AND sep.user_id = :u) " \
        "OR EXISTS (SELECT 1 FROM schedule_entry_organizers seo WHERE seo.schedule_entry_id = se.id AND seo.user_id = :u)",
        u: user.id
      )
    end
    rel.map { |r| evenement(r, hub, coordination) }
  end

  def evenement(recording, hub, coordination)
    e = recording.recordable
    projet = recording.bucket
    ouvrable = coordination.include?(projet.id) || !projet.academy?
    site = (UrlWeb.sure(projet.training_type&.website_url) if projet.academy?) # un lien seulement vers une adresse http(s)
    organisateurs = e.organizers.to_a
    {
      id: recording.id, title: recording.title,
      starts_at: e.starts_at.iso8601, ends_at: e.ends_at&.iso8601, all_day: !!e.all_day,
      location: e.location.presence, cancelled: e.cancelled?,
      project: projet.name, project_id: projet.id, archived: projet.archived?,
      # Le hub du projet, sauf s'il n'est pas le mien (projet builder) : alors
      # celui depuis lequel je le vois, comme « Mes tâches ».
      hub_id: hubs.any? { _1.id == projet.hub_id } ? projet.hub_id : hub.id,
      pole: cle_de_pole(projet.pole, hub),
      organizers: organisateurs.map(&:display_name),
      participants: e.participants.size,
      mine: e.participants.any? { _1.id == user.id },
      organizes: organisateurs.any? { _1.id == user.id },
      openable: ouvrable, website_url: (ouvrable ? nil : site)
    }
  end

  # La clé de pastille d'un pôle, la même d'un hub à l'autre (« Academy » de
  # Wallonie et de Catalunya s'allument ensemble) : sa clé canonique s'il est
  # activé, « pole-<id> » pour un pôle propre au hub, sinon « Transversal ».
  def cle_de_pole(pole, hub)
    # Un pôle propre au hub (sans clé canonique) garde sa pastille, comme en v1.
    cle = (pole.canonical_key.presence || "pole-#{pole.id}" if pole&.enabled? && pole.hub_id == hub.id)
    cle ||= TRANSVERSAL
    @libelles ||= {}
    @libelles[cle] ||= { key: cle,
                         label: cle == TRANSVERSAL ? I18n.t("ui.cal_hub_transversal") : pole.label,
                         color: ApplicationController.helpers.pole_color_of(cle == TRANSVERSAL ? nil : pole) }
    cle
  end

  # Les pastilles présentes dans la période, dans l'ordre canonique, puis
  # « Transversal ».
  def poles
    evenements
    cles = (@libelles || {}).keys
    ordre = Pole::CANONICAL_KEYS + [ TRANSVERSAL ]
    cles.sort_by { |k| ordre.index(k) || ordre.size }.map { @libelles[_1] }
  end

  def conges
    hubs.flat_map do |hub|
      jours = hub.training_holidays.where(date: debut..fin).to_a
      TrainingHoliday.ranges(jours).map { |du, au, label| { hub_id: hub.id, du: du.iso8601, au: au.iso8601, label: label } }
    end
  end

  def anniversaires
    gens = User.where(id: Membership.where(hub_id: hubs.map(&:id)).select(:user_id)).where(kind: "human")
    User.birthdays_by_day(gens, debut..fin).flat_map do |jour, personnes|
      personnes.map { |p| { date: jour.iso8601, name: p.display_name } }
    end.sort_by { _1[:date] }
  end
end
