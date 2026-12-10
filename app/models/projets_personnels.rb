# v2 : la liste des projets, tous mes hubs fusionnés (comme « Mes tâches » et
# l'Agenda).
#
# Aucune règle d'accès n'est réécrite ici. Hub par hub, on reprend celles de
# l'annuaire v1 (`ProjectsController#directory`) :
#   · ce qu'on peut LIRE : `Project.readable_in_hub` (ni corbeille, ni gabarit,
#     une session Academy seulement si on a le droit de l'ouvrir) ;
#   · « Mes projets » = ceux dont je suis membre (la vue par défaut, décision
#     du 2026-11-30 : chacun voit d'abord ce qui le concerne) ;
#   · « Tous les projets » = tout ce que je peux lire, en lecture seule là où
#     `accessible_to` ne me laisse pas écrire.
# L'épingle est celle de l'accueil v1 (`ProjectMembership#starred`), le point
# « nouveau » dit qu'un autre que moi a agi depuis ma dernière visite.
class ProjetsPersonnels
  VUES = %w[miens tous].freeze
  RESUME_MAX = 160
  VISAGES = 3

  attr_reader :user, :vue

  def initialize(user, vue: "miens")
    @user = user
    @vue = VUES.include?(vue) ? vue : "miens"
  end

  def hubs
    @hubs ||= user.memberships.includes(:hub).order(:created_at, :id).map(&:hub)
  end

  def as_json(*)
    { vue: vue, hubs: hubs.map { |h| { id: h.id, name: h.name } }, projets: projets }
  end

  def projets
    @projets ||= construire(hubs.flat_map { |hub| projets_du(hub).map { |p| [ p, hub ] } })
  end

  # Les lignes d'une RELATION de projets d'un seul hub (la page d'un dossier) :
  # la même ligne que la liste, avec la même règle d'écriture (`accessible_to`).
  # La relation est celle de l'appelant, qui a déjà posé sa règle de lecture.
  def lignes_du_hub(hub, relation)
    @ecrivables ||= {}
    @ecrivables[hub.id] ||= Project.accessible_to(user, hub).pluck(:id).to_set
    construire(relation.with_rich_text_description.with_attached_icon.includes(:pole, :members).to_a.map { |p| [ p, hub ] })
  end

  private

  def construire(lignes)
    ids = lignes.map { |p, _| p.id }
    @appartenances = ProjectMembership.where(user: user, project_id: ids).pluck(:project_id, :starred, :created_at)
                                      .to_h { |id, etoile, depuis| [ id, { etoile: etoile, depuis: depuis } ] }
    @activite = Event.where(bucket_id: ids).group(:bucket_id).maximum(:created_at)
    @activite_des_autres = Event.where(bucket_id: ids).where.not(actor_id: user.id).group(:bucket_id).maximum(:created_at)
    @visites = dernieres_visites(ids)
    # Comme l'annuaire v1 : mes projets d'abord, puis la dernière activité.
    lignes.map { |p, hub| ligne(p, hub) }
          .sort_by { |l| [ l[:member] ? 0 : 1, -Time.iso8601(l[:derniere_activite]).to_f, l[:name].downcase ] }
  end

  def projets_du(hub)
    rel = Project.readable_in_hub(user, hub)
    rel = rel.where(id: ProjectMembership.where(user: user).select(:project_id)) if vue == "miens"
    @ecrivables ||= {}
    @ecrivables[hub.id] = Project.accessible_to(user, hub).pluck(:id).to_set
    rel.with_rich_text_description.with_attached_icon.includes(:pole, :members).to_a
  end

  # Ma dernière visite d'un projet : sa page, OU n'importe lequel de ses
  # éléments (on arrive souvent par une notification, une tâche, un message,
  # qui n'écrivent que `RecordingVisit`).
  def dernieres_visites(ids)
    page = ProjectVisit.where(user: user, project_id: ids).pluck(:project_id, :visited_at).to_h
    elements = RecordingVisit.where(user: user).joins(:recording).where(recordings: { bucket_id: ids })
                             .group("recordings.bucket_id").maximum(:visited_at)
    page.merge(elements) { |_, a, b| [ a, b ].max }
  end

  def ligne(projet, hub)
    appartenance = @appartenances[projet.id]
    membres = projet.members.select(&:human?).sort_by { _1.display_name.to_s.downcase }
    derniere = @activite[projet.id] || projet.updated_at
    {
      id: projet.id, name: projet.name,
      hub_id: projet.hub_id, # `readable_in_hub` est borné au hub lu : c'est toujours le mien
      folder_id: projet.folder_id, # le dossier où il est rangé (le geste « Ranger dans… » en part)
      kind: I18n.t("enums.project_kind.#{projet.kind}", default: projet.kind),
      pole: pole(projet.pole),
      resume: projet.description.to_plain_text.to_s.squish.truncate(RESUME_MAX).presence,
      archived: projet.status == "archived",
      hq: projet.hq?,
      member: appartenance.present?,
      starred: appartenance.present? && appartenance[:etoile],
      read_only: !@ecrivables[hub.id].include?(projet.id),
      membres: membres.first(VISAGES).map { |u| { id: u.id, name: u.display_name } },
      membres_total: membres.size,
      derniere_activite: derniere.iso8601,
      nouveau: nouveau?(projet, appartenance)
    }
  end

  # Un autre que moi a agi depuis ma dernière visite. Jamais visité : depuis mon
  # arrivée dans le projet. Pas membre : pas de point, ce n'est pas mon fil.
  def nouveau?(projet, appartenance)
    return false unless appartenance

    autre = @activite_des_autres[projet.id]
    reference = @visites[projet.id] || appartenance[:depuis]
    autre.present? && (reference.nil? || autre > reference)
  end

  def pole(pole)
    return nil unless pole&.enabled?

    { key: pole.canonical_key.presence || "pole-#{pole.id}", label: pole.label,
      color: ApplicationController.helpers.pole_color_of(pole) }
  end
end
