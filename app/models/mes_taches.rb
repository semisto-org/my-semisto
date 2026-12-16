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
  def self.ligne(recording, prioritaire: false, hub_id: recording.bucket&.hub_id, detail: false)
    liste = recording.recordable_type == "Todo" ? recording.ancestor_todolist : nil
    liste = nil if liste&.recordable.try(:loose)
    {
      id: recording.id, title: recording.title, type: recording.recordable_type,
      # Une tâche des « Tâches » du collectif n'a pas de projet : la section en tient lieu.
      due_on: recording.recordable.try(:due_on),
      project: (recording.bucket.is_a?(Library) ? recording.ancestor_todoset&.title : recording.bucket&.name),
      project_id: (recording.bucket_id if recording.bucket.is_a?(Project)), hub_id: hub_id,
      collectif: recording.bucket.is_a?(Library),
      list: liste&.title, prioritaire: prioritaire,
      completable: recording.recordable_type == "Todo",
      # A to-do under a project's To-dos tool opens on its React page; a card
      # subtask or a retrospective action keeps the v1 page.
      in_todoset: recording.recordable_type == "Todo" && recording.bucket.is_a?(Project) && recording.ancestor_todoset.present?,
      # « Déplacer » (`TaskMove`) : seule une to-do de liste se déplace d'ici ;
      # `place` est la destination où elle est déjà, à ne pas proposer.
      deplacable: TaskMove.movable?(recording),
      place: TaskMove.movable?(recording) ? TaskMove.place_of(recording) : nil
    }.merge(detail ? details(recording) : {})
  end

  # Ce que l'écran « Mes tâches » ajoute à la ligne (l'accueil n'en a pas besoin).
  def self.details(recording)
    {
      # Les pastilles de la v1 (`my_tasks/_row`) : les personnes assignées, le prénom en pastille.
      assignees: assignees_de(recording),
      # Le sous-groupe de la v1 (`MyTasksController#sous_groupe`) : sa liste, ou la colonne d'une carte
      # (« Table de cartes : <colonne> » côté écran). `carte` dit que la ligne est une carte.
      carte: recording.recordable_type == "Card",
      colonne: recording.recordable_type == "Card" ? recording.recordable.try(:column)&.display_name.to_s.presence : nil,
      # Le pôle du projet : la pastille colorée du groupement projet puis liste (`pole_color`, encre lisible).
      pole: pole_de(recording.bucket),
      # Où mène le titre du sous-groupe (la liste, le tableau) : la page React quand elle existe (`LienV2`).
      lieu: lieu_de(recording),
      # L'adresse React de la ligne (une carte, une to-do d'un autre outil) quand elle en a une.
      lien: LienV2.app_path(recording)
    }
  end

  def self.assignees_de(recording)
    Array(recording.recordable.try(:assignees)).map { |u| { id: u.id, name: u.full_name, short: u.display_name } }
  end

  # { key, label, color, ink } : la couleur du pôle (prune par défaut) et son encre calculée pour être lue (#1030).
  def self.pole_de(projet)
    return nil unless projet.is_a?(Project)

    aide = ApplicationController.helpers
    { key: projet.pole&.canonical_key || "default", label: projet.pole&.label,
      color: aide.pole_color(projet), ink: aide.pole_ink(projet) }
  end

  # { id, title, url } : le contenant de la ligne (sa liste, y compris les tâches libres, ou le tableau d'une carte) ; `url` est nul sans écran React.
  def self.lieu_de(recording)
    cible = recording.recordable_type == "Card" ? recording.root_recording : recording.ancestor_todolist
    return nil if cible.nil?

    { id: cible.id, title: cible.title, url: LienV2.app_path(cible) }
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
  def par_hub(&)
    paires = hubs.flat_map { |hub| yield(hub).map { |r| [ r, hub ] } }.uniq { |r, _| r.id }
    precharger(paires.map(&:first))
    paires
  end

  # Les assignés (pastilles) et la colonne d'une carte : un lot par classe, jamais une requête par ligne.
  def precharger(recordings)
    recordings.filter_map(&:recordable).group_by(&:class).each do |klass, lot|
      assocs = %i[assignees column].select { |nom| klass.reflect_on_association(nom) }
      ActiveRecord::Associations::Preloader.new(records: lot, associations: assocs).call if assocs.any?
    end
  end

  def ligne(recording, hub, prioritaire: false)
    hub_projet = recording.bucket&.hub_id
    self.class.ligne(recording, prioritaire: prioritaire, hub_id: ids_membre.include?(hub_projet) ? hub_projet : hub.id, detail: true)
  end

  def faite(recording, hub) = ligne(recording, hub).merge(completed_at: recording.recordable.completed_at&.iso8601)

  def confiees_de(methode)
    triplets = hubs.flat_map { |hub| MyTasksQuery.new(user, hub).public_send(methode).map { |personne, r| [ personne, r, hub ] } }
                   .uniq { |personne, r, _| [ personne.id, r.id ] }
    precharger(triplets.map { |_, r, _| r })
    triplets
  end

  def grouper(paires, faites: false)
    paires.group_by(&:first).map do |personne, triplets|
      lignes = triplets.map { |_, r, hub| faites ? faite(r, hub) : ligne(r, hub) }
      { person: { id: personne.id, name: personne.full_name }, taches: yield(lignes) }
    end.sort_by { |g| g[:person][:name].to_s.downcase }
  end

  def trier(lignes) = lignes.sort_by { |t| [ t[:due_on] || Date.new(9999), t[:id] ] }

  def rappels(ouverts:)
    base = PersonalReminder.where(user: user, hub_id: hubs.map(&:id)).preload(:saved_message, :rich_text_notes)
    base = ouverts ? base.open.ordered : base.completed.order(completed_at: :desc).limit(MyTasksQuery::COMPLETED_LIMIT)
    base.map do |p|
      { id: p.id, title: p.title, due_on: p.due_on, hub_id: p.hub_id, completed_at: p.completed_at&.iso8601,
        # « Voir le message » : un rappel né d'un message gardé de côté ramène au message (porte `/ouvrir/message_garde`).
        saved_message_id: p.saved_message&.id,
        # Le post-it montre le début de ses détails (2026-12-16).
        notes_excerpt: p.notes_excerpt }
    end
  end
end
