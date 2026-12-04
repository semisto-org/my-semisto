# v2 : « Mes tâches », tous hubs fusionnés (décision 2026-11-30 : la couche
# perso n'a pas de hub courant, chaque ligne porte son hub).
#
# Aucune règle n'est réécrite ici. Chaque liste réemploie, hub par hub, ce que
# l'écran v1 lit déjà : `MyTasksQuery` (ouvertes, terminées, confiées),
# `UpNextItem.recordings_for` (« ma journée », la liste choisie à la main) et
# `PersonalReminder` (le rappel à soi). On ne fait que fusionner, dédoublonner
# (le projet builder revient par chaque hub, exception de `visible_to`) et
# mettre en forme.
class MesTaches
  attr_reader :user

  def initialize(user)
    @user = user
  end

  def hubs
    @hubs ||= user.memberships.includes(:hub).order(:created_at, :id).map(&:hub)
  end

  # La ligne d'une tâche, la même pour l'accueil et pour cet écran. Le hub est
  # celui du PROJET, sauf quand la personne n'en est pas membre (le projet
  # builder, visible de tous les hubs) : on donne alors le hub depuis lequel
  # elle le voit, sinon ses gestes (X-Hub-Id) seraient refusés.
  def self.ligne(recording, prioritaire: false, hub_id: recording.bucket&.hub_id)
    liste = recording.recordable_type == "Todo" ? recording.ancestor_todolist : nil
    liste = nil if liste&.recordable.try(:loose)
    {
      id: recording.id, title: recording.title, type: recording.recordable_type,
      due_on: recording.recordable.try(:due_on), project: recording.bucket&.name,
      project_id: recording.bucket_id, hub_id: hub_id,
      list: liste&.title, prioritaire: prioritaire,
      completable: recording.recordable_type == "Todo",
      # A to-do under a project's To-dos tool opens on its React page; a card
      # subtask or a retrospective action keeps the v1 page.
      in_todoset: recording.recordable_type == "Todo" && recording.bucket.is_a?(Project) && recording.ancestor_todoset.present?,
      # « Déplacer » (`TaskMove`) : seule une to-do de liste se déplace d'ici ;
      # `place` est la destination où elle est déjà, à ne pas proposer.
      deplacable: TaskMove.movable?(recording),
      place: TaskMove.movable?(recording) ? TaskMove.place_of(recording) : nil
    }
  end

  # Ouvertes : ce qui m'est assigné + ce que j'ai mis dans « ma journée », et
  # mes rappels. `prioritaire` dit ce qui est dans « ma journée ».
  def ouvertes
    a_suivre = par_hub { |hub| UpNextItem.recordings_for(user, hub) }
    ids_a_suivre = a_suivre.map { |r, _| r.id }.to_set
    assignees = par_hub { |hub| MyTasksQuery.new(user, hub).open_recordings }
    ids_assignees = assignees.map { |r, _| r.id }.to_set
    hors_liste = a_suivre.reject { |r, _| ids_assignees.include?(r.id) }

    taches = (assignees + hors_liste).map { |r, hub| ligne(r, hub, prioritaire: ids_a_suivre.include?(r.id)) }
    { taches: trier(taches), rappels: rappels(ouverts: true) }
  end

  # Les dernières terminées, toutes origines, la plus récente en tête : la même
  # borne que la v1 (`MyTasksQuery::COMPLETED_LIMIT`), sur l'ensemble des hubs.
  def terminees
    recs = par_hub { |hub| MyTasksQuery.new(user, hub).completed_recordings }
    recs = recs.sort_by { |r, _| r.recordable.completed_at || Time.at(0) }.reverse.first(MyTasksQuery::COMPLETED_LIMIT)
    { taches: recs.map { |r, hub| faite(r, hub) },
      rappels: rappels(ouverts: false) }
  end

  # « Assignées par moi » : groupées par la personne à qui JE l'ai confiée (la
  # ligne d'assignation, pas `assignees.first`, règle de `MyTasksQuery`).
  def confiees
    grouper(confiees_de(:delegated_pairs)) { |lignes| trier(lignes) }
  end

  # ISC-881 : ce que j'ai confié et qui est fait, la plus récente en tête, la
  # même borne que la v1. Sans ça, on ne sait pas si ce qu'on a confié a avancé.
  def confiees_terminees
    paires = confiees_de(:completed_delegated_pairs)
               .sort_by { |_, r, _| r.recordable.completed_at || Time.at(0) }.reverse
               .first(MyTasksQuery::COMPLETED_LIMIT)
    grouper(paires, faites: true) { |lignes| lignes }
  end

  private

  def ids_membre = @ids_membre ||= hubs.map(&:id).to_set

  # [recording, hub qui l'a trouvé], sans doublon (le premier hub gagne).
  def par_hub(&) = hubs.flat_map { |hub| yield(hub).map { |r| [ r, hub ] } }.uniq { |r, _| r.id }

  def ligne(recording, hub, prioritaire: false)
    hub_projet = recording.bucket&.hub_id
    self.class.ligne(recording, prioritaire: prioritaire, hub_id: ids_membre.include?(hub_projet) ? hub_projet : hub.id)
  end

  def faite(recording, hub) = ligne(recording, hub).merge(completed_at: recording.recordable.completed_at&.iso8601)

  def confiees_de(methode)
    hubs.flat_map { |hub| MyTasksQuery.new(user, hub).public_send(methode).map { |personne, r| [ personne, r, hub ] } }
        .uniq { |personne, r, _| [ personne.id, r.id ] }
  end

  def grouper(paires, faites: false)
    paires.group_by(&:first).map do |personne, triplets|
      lignes = triplets.map { |_, r, hub| faites ? faite(r, hub) : ligne(r, hub) }
      { person: { id: personne.id, name: personne.full_name }, taches: yield(lignes) }
    end.sort_by { |g| g[:person][:name].to_s.downcase }
  end

  def trier(lignes) = lignes.sort_by { |t| [ t[:due_on] || Date.new(9999), t[:id] ] }

  def rappels(ouverts:)
    base = PersonalReminder.where(user: user, hub_id: hubs.map(&:id))
    base = ouverts ? base.open.ordered : base.completed.order(completed_at: :desc).limit(MyTasksQuery::COMPLETED_LIMIT)
    base.map do |p|
      { id: p.id, title: p.title, due_on: p.due_on, hub_id: p.hub_id, completed_at: p.completed_at&.iso8601 }
    end
  end
end
