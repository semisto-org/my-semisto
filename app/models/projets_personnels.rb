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
  VUES = %w[mine all].freeze
  RESUME_MAX = 160
  VISAGES = 3
  ACTIFS_MAX = 12

  attr_reader :user, :vue

  def initialize(user, vue: "mine")
    @user = user
    @vue = VUES.include?(vue) ? vue : "mine"
  end

  def hubs
    @hubs ||= user.memberships.includes(:hub).order(:created_at, :id).map(&:hub)
  end

  def as_json(*)
    { vue: vue, hubs: hubs.map { |h| { id: h.id, name: h.name } }, types: types, dossiers: dossiers, projets: projets, accueil: accueil }
  end

  # Les types de projet, dans l'ordre de `Project::KINDS` : l'annuaire range les projets sans
  # dossier par type, dans cet ordre (`ProjectsController#grouper_pour_annuaire`).
  def types
    Project::KINDS.map { |k| { key: k, label: I18n.t("enums.project_kind.#{k}", default: k) } }
  end

  # Les dossiers de mes hubs dans l'ordre posé à la main (`Folder.ordered`), comme l'annuaire v1
  # (`grouper_pour_annuaire`) : le groupe d'un dossier n'existe que s'il porte un projet que je lis.
  # Un nom de dossier ne fuit jamais : sur la règle de `DossiersDesProjets#rangee`, hub par hub, un
  # dossier qui porte des projets actifs dont AUCUN ne m'est lisible (`readable_in_hub`) n'est pas
  # envoyé ; un dossier vide reste envoyé. (La rangée « Dossiers » vient de `/my/folders`.)
  def dossiers
    hubs.flat_map do |hub|
      readable = Project.readable_in_hub(user, hub).where.not(folder_id: nil).distinct.pluck(:folder_id).to_set
      populated = hub.projects.active.where(is_template: false).where.not(folder_id: nil).distinct.pluck(:folder_id).to_set
      hub.folders.ordered.reject { |f| populated.include?(f.id) && !readable.include?(f.id) }
         .map { |f| { id: f.id, hub_id: hub.id, name: f.name, icon: f.icon.presence } }
    end
  end

  # Ce que l'accueil v1 (`projects#index`) montre au-dessus des listes, hub par hub, sur la MÊME
  # règle de lecture que lui (`accessible_to`, actifs, hors gabarits) : le QG du hub, les projets mis
  # en avant (un par pôle), les personnes actives des dernières 24 h (acteurs d'un événement dans un
  # de ces projets, douze au plus) et les modèles actifs du hub (« à partir d'un modèle », ouverts à
  # tout membre comme en v1). Rien d'un hub dont je ne suis pas membre : `hubs` est borné à mes
  # appartenances.
  def accueil
    @accueil ||= begin
      output = { qg: [], mis_en_avant: [], actifs: [], modeles: [], recents: [] }
      hubs.each do |hub|
        visible = Project.accessible_to(user, hub).active.where(is_template: false)
                          .with_rich_text_description.with_attached_icon.includes(:pole, :members).to_a
        ids = visible.map(&:id).to_set
        @ecrivables ||= {}
        @ecrivables[hub.id] ||= Project.accessible_to(user, hub).pluck(:id).to_set
        qg = visible.find(&:hq?)
        featured = visible.select { |p| p.featured? && !p.hq? }.sort_by { |p| p.name.to_s.downcase }
        output[:qg].concat(construire([ qg ].compact.map { |p| [ p, hub ] }))
        output[:mis_en_avant].concat(construire(featured.map { |p| [ p, hub ] }).sort_by { |l| featured.index { |p| p.id == l[:id] } })
        active = Event.where(bucket_id: ids.to_a).where("created_at > ?", 24.hours.ago).distinct.pluck(:actor_id)
        if active.any?
          people = User.where(id: active).limit(ACTIFS_MAX).to_a
          output[:actifs] << { hub_id: hub.id, total: active.size, personnes: people.map { |u| { id: u.id, name: u.display_name } } }
        end
        output[:recents].concat(recemment_visites(hub, visible, qg, featured))
        output[:modeles].concat(hub.projects.active.where(is_template: true).order(:name).map { |m| { id: m.id, name: m.name, hub_id: hub.id } })
      end
      output
    end
  end

  def projets
    @projets ||= construire(hubs.flat_map { |hub| projets_du(hub).map { |p| [ p, hub ] } })
  end

  # Les lignes d'une RELATION de projets d'un seul hub (la page d'un dossier) :
  # la même ligne que la liste, avec la même règle d'écriture (`accessible_to`).
  # La relation est celle de l'appelant, qui a déjà posé sa règle de lecture.
  def lignes_du_hub(hub, relationship)
    @ecrivables ||= {}
    @ecrivables[hub.id] ||= Project.accessible_to(user, hub).pluck(:id).to_set
    construire(relationship.with_rich_text_description.with_attached_icon.includes(:pole, :members).to_a.map { |p| [ p, hub ] })
  end

  private

  # « Récemment visités » de l'accueil v1 (H4, 1159) : jusqu'à dix projets que j'ai OUVERTS (`ProjectVisit`,
  # la trace de la page du projet : un lecteur n'en laisse pas), non étoilés, hors QG et projets mis en
  # avant (déjà montrés plus haut), du plus récent au plus ancien. La v1 complétait par les projets jamais
  # visités ; l'écran React liste déjà tous mes projets dessous, la rangée ne montre que ce qui a été visité.
  RECENTS_MAX = 10

  def recemment_visites(hub, visible, qg, featured)
    exclus = ([ qg ] + featured).compact.map(&:id).to_set
    ids = visible.map(&:id)
    stars = ProjectMembership.where(user: user, project_id: ids, starred: true).pluck(:project_id).to_set
    visits = ProjectVisit.where(user: user, project_id: ids).pluck(:project_id, :visited_at).to_h
    visible.select { |p| visits.key?(p.id) && !stars.include?(p.id) && exclus.exclude?(p.id) }
            .sort_by { |p| -visits[p.id].to_f }.first(RECENTS_MAX)
            .map { |p| { id: p.id, name: p.name, hub_id: hub.id } }
  end

  def construire(rows)
    ids = rows.map { |p, _| p.id }
    @appartenances = ProjectMembership.where(user: user, project_id: ids).pluck(:project_id, :starred, :created_at)
                                      .to_h { |id, star, from| [ id, { etoile: star, depuis: from } ] }
    @activite = Event.where(bucket_id: ids).group(:bucket_id).maximum(:created_at)
    @activite_des_autres = Event.where(bucket_id: ids).where.not(actor_id: user.id).group(:bucket_id).maximum(:created_at)
    @visites = dernieres_visites(ids)
    # Comme l'annuaire v1 : mes projets d'abord, puis la dernière activité.
    rows.map { |p, hub| ligne(p, hub) }
          .sort_by { |l| [ l[:member] ? 0 : 1, -Time.iso8601(l[:derniere_activite]).to_f, l[:name].downcase ] }
  end

  def projets_du(hub)
    rel = Project.readable_in_hub(user, hub)
    rel = rel.where(id: ProjectMembership.where(user: user).select(:project_id)) if vue == "mine"
    @ecrivables ||= {}
    @ecrivables[hub.id] = Project.accessible_to(user, hub).pluck(:id).to_set
    rel.with_rich_text_description.with_attached_icon.includes(:pole, :members).to_a
  end

  # Ma dernière visite d'un projet : sa page, OU n'importe lequel de ses
  # éléments (on arrive souvent par une notification, une tâche, un message,
  # qui n'écrivent que `RecordingVisit`).
  def dernieres_visites(ids)
    page = ProjectVisit.where(user: user, project_id: ids).pluck(:project_id, :visited_at).to_h
    items = RecordingVisit.where(user: user).joins(:recording).where(recordings: { bucket_id: ids })
                             .group("recordings.bucket_id").maximum(:visited_at)
    page.merge(items) { |_, a, b| [ a, b ].max }
  end

  def ligne(project, hub)
    belonging = @appartenances[project.id]
    members = project.members.select(&:human?).sort_by { _1.display_name.to_s.downcase }
    last = @activite[project.id] || project.updated_at
    {
      id: project.id, name: project.name,
      hub_id: project.hub_id, # `readable_in_hub` est borné au hub lu : c'est toujours le mien
      folder_id: project.folder_id, # le dossier où il est rangé (le geste « Ranger dans… » en part)
      kind: I18n.t("enums.project_kind.#{project.kind}", default: project.kind),
      kind_key: project.kind,
      featured: project.featured? && !project.hq?,
      ouvert: project.access == "all_access", # le badge « Ouvert à tous » de l'annuaire
      pole: pole(project.pole),
      resume: project.description.to_plain_text.to_s.squish.truncate(RESUME_MAX).presence,
      archived: project.status == "archived",
      hq: project.hq?,
      member: belonging.present?,
      starred: belonging.present? && belonging[:etoile],
      read_only: !@ecrivables[hub.id].include?(project.id),
      membres: members.first(VISAGES).map { |u| { id: u.id, name: u.display_name } },
      membres_total: members.size,
      derniere_activite: last.iso8601,
      nouveau: nouveau?(project, belonging)
    }
  end

  # Un autre que moi a agi depuis ma dernière visite. Jamais visité : depuis mon
  # arrivée dans le projet. Pas membre : pas de point, ce n'est pas mon fil.
  def nouveau?(project, belonging)
    return false unless belonging

    other = @activite_des_autres[project.id]
    reference = @visites[project.id] || belonging[:depuis]
    other.present? && (reference.nil? || other > reference)
  end

  def pole(pole)
    return nil unless pole&.enabled?

    { key: pole.canonical_key.presence || "pole-#{pole.id}", label: pole.label,
      color: ApplicationController.helpers.pole_color_of(pole) }
  end
end
