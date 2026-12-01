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
  # celui du PROJET, jamais celui de la boucle qui l'a trouvée.
  def self.ligne(recording, prioritaire: false)
    liste = recording.recordable_type == "Todo" ? recording.ancestor_todolist : nil
    liste = nil if liste&.recordable.try(:loose)
    {
      id: recording.id, title: recording.title, type: recording.recordable_type,
      due_on: recording.recordable.try(:due_on), project: recording.bucket&.name,
      project_id: recording.bucket_id, hub_id: recording.bucket&.hub_id,
      list: liste&.title, prioritaire: prioritaire,
      completable: recording.recordable_type == "Todo"
    }
  end

  # Ouvertes : ce qui m'est assigné + ce que j'ai mis dans « ma journée », et
  # mes rappels. `prioritaire` dit ce qui est dans « ma journée ».
  def ouvertes
    a_suivre = hubs.flat_map { |hub| UpNextItem.recordings_for(user, hub) }.uniq(&:id)
    ids_a_suivre = a_suivre.map(&:id).to_set
    assignees = hubs.flat_map { |hub| MyTasksQuery.new(user, hub).open_recordings }.uniq(&:id)
    hors_liste = a_suivre.reject { |r| assignees.any? { |a| a.id == r.id } }

    taches = (assignees + hors_liste).map { |r| self.class.ligne(r, prioritaire: ids_a_suivre.include?(r.id)) }
    { taches: trier(taches), rappels: rappels(ouverts: true) }
  end

  # Les dernières terminées, toutes origines, la plus récente en tête : la même
  # borne que la v1 (`MyTasksQuery::COMPLETED_LIMIT`), sur l'ensemble des hubs.
  def terminees
    recs = hubs.flat_map { |hub| MyTasksQuery.new(user, hub).completed_recordings }.uniq(&:id)
    recs = recs.sort_by { |r| r.recordable.completed_at || Time.at(0) }.reverse.first(MyTasksQuery::COMPLETED_LIMIT)
    { taches: recs.map { |r| self.class.ligne(r).merge(completed_at: r.recordable.completed_at&.iso8601) },
      rappels: rappels(ouverts: false) }
  end

  # « Assignées par moi » : groupées par la personne à qui JE l'ai confiée (la
  # ligne d'assignation, pas `assignees.first`, règle de `MyTasksQuery`).
  def confiees
    paires = hubs.flat_map { |hub| MyTasksQuery.new(user, hub).delegated_pairs }
                 .uniq { |personne, r| [ personne.id, r.id ] }
    paires.group_by(&:first).map do |personne, couples|
      { person: { id: personne.id, name: personne.full_name },
        taches: trier(couples.map { |_, r| self.class.ligne(r) }) }
    end.sort_by { |g| g[:person][:name].to_s.downcase }
  end

  private

  def trier(lignes) = lignes.sort_by { |t| [ t[:due_on] || Date.new(9999), t[:id] ] }

  def rappels(ouverts:)
    base = PersonalReminder.where(user: user, hub_id: hubs.map(&:id))
    base = ouverts ? base.open.ordered : base.completed.order(completed_at: :desc).limit(MyTasksQuery::COMPLETED_LIMIT)
    base.map do |p|
      { id: p.id, title: p.title, due_on: p.due_on, hub_id: p.hub_id, completed_at: p.completed_at&.iso8601 }
    end
  end
end
