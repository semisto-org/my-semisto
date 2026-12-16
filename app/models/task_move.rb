# « Mes tâches » — DÉPLACER une tâche sans quitter la popup. Mohammad, relayé
# par Michael le 2026-10-28 : « pouvoir déplacer une tâche dans une autre liste /
# un autre projet facilement depuis cette modale […] aussi avec les nouveaux
# "rappels", qu'il pourrait utiliser un peu comme une inbox avant tri ».
#
# Deux sources, une seule table de destinations :
#
#   • une TO-DO de liste — elle déménage par `Recording#move_to_list!`, le geste
#     « Déplacer » de l'écran To-dos (T-g) : bucket, sous-tâches, commentaires
#     suivent. Rien n'est réécrit ici ;
#   • un RAPPEL (`PersonalReminder`) — il n'a pas de projet : le ranger, c'est le
#     faire NAÎTRE en to-do dans la destination (`TodoComposer.add!`, assignée à
#     soi, échéance gardée), puis effacer le post-it. L'inbox se vide en triant.
#
# LES DESTINATIONS sont les projets de la création rapide (`QuickTask#projects` :
# les miens et ceux ouverts à tout le hub, avec un outil To-dos, hors design) —
# le même « où une to-do peut naître », sans quoi on pourrait créer là où l'on
# ne peut pas ranger, ou l'inverse. Par projet : ses « Tâches libres » d'abord
# (le tri le plus court — on range le projet, on choisira la liste plus tard),
# puis ses listes et leurs groupes, « Liste › Groupe » comme l'écran To-dos.
#
# Une destination voyage en une chaîne : `list:<id du recording>` pour une liste
# ou un groupe, `project:<id>` pour les tâches libres d'un projet — la liste
# système ne naît qu'au premier dépôt (`loose_todolist!`), jamais à l'affichage.
class TaskMove
  class Refused < StandardError; end

  attr_reader :user, :hub

  def initialize(user:, hub:)
    @user = user
    @hub = hub
  end

  # Une to-do ne se déplace d'ici que si elle vit DANS une liste : une carte a
  # sa colonne, une sous-tâche son porteur — leurs gestes sont ailleurs.
  def self.movable?(recording)
    recording.recordable_type == "Todo" &&
      Recording::TODO_CONTAINER_TYPES.include?(recording.parent&.recordable_type)
  end

  def projects = @projects ||= QuickTask.new(user: user, hub: hub).projects

  # [[nom du projet, [[libellé, valeur], …]], …] — prêt pour
  # `grouped_options_for_select`. `exclude` retire l'endroit où la tâche est
  # déjà : un déplacement sur place n'est pas un geste.
  def destinations(exclude: nil)
    listes_par_projet = listes_rangees
    projects.map do |projet|
      entrees = [ [ I18n.t("ui.taches_libres"), "project:#{projet.id}" ] ]
      listes_par_projet.fetch(projet.id, []).each do |liste, groupes|
        entrees << [ liste.title, "list:#{liste.id}" ]
        groupes.each { |g| entrees << [ "#{liste.title} › #{g.title}", "list:#{g.id}" ] }
      end
      entrees = entrees.reject { |(_, valeur)| valeur == exclude } if exclude
      [ projet.name, entrees ]
    end
  end

  # La valeur qui désigne l'endroit actuel d'une to-do, à exclure du menu.
  def self.place_of(recording)
    parent = recording.parent
    return unless parent
    parent.recordable.try(:loose?) ? "project:#{recording.bucket_id}" : "list:#{parent.id}"
  end

  # Déplace la to-do et rend sa nouvelle liste.
  def move_todo!(recording, destination)
    raise Refused unless self.class.movable?(recording)
    raise Refused unless ecrivable?(recording.bucket)

    liste = resoudre!(destination)
    return liste if liste.id == recording.parent_id

    recording.move_to_list!(liste, actor: user)
    liste
  end

  # Range le rappel : la to-do naît, le rappel s'efface. Rend la to-do.
  def file_reminder!(reminder, destination)
    raise Refused if reminder.completed?

    liste = resoudre!(destination)
    ActiveRecord::Base.transaction do
      # Les détails du rappel deviennent les notes de la tâche, fichiers compris.
      notes = reminder.notes? ? reminder.notes.body.to_html : nil
      todo = TodoComposer.add!(liste, creator: user,
                                      attrs: { title: reminder.title, due_on: reminder.due_on, notes: notes,
                                               assignee_ids: [ user.id ] })
      reminder.destroy!
      todo
    end
  end

  # Le libellé de l'arrivée, pour le compte rendu : « Projet › Liste ».
  def self.label_for(liste)
    lieu = liste.recordable.try(:loose?) ? I18n.t("ui.taches_libres") : liste.title
    lieu = "#{liste.parent.title} › #{lieu}" if liste.recordable_type == "TodoGroup"
    "#{liste.bucket.name} › #{lieu}"
  end

  private

  # Toujours résolue DANS la table offerte : un id forgé (autre hub, projet en
  # lecture seule, projet design) ne désigne rien et le geste est refusé.
  def resoudre!(destination)
    genre, id = destination.to_s.split(":", 2)
    case genre
    when "project"
      projet = projects.find { |p| p.id == id.to_i } or raise Refused
      projet.tools.enabled.find_by(kind: "todoset").root_recording.loose_todolist!(creator: user)
    when "list"
      liste = Recording.active.where(recordable_type: Recording::TODO_CONTAINER_TYPES,
                                     bucket_id: projects.map(&:id)).find_by(id: id) or raise Refused
      raise Refused if liste.recordable_type == "Todolist" && liste.recordable.loose?
      liste
    else
      raise Refused
    end
  end

  def ecrivable?(projet) = projet.writable_by?(user)

  # Toutes les listes (et leurs groupes) des projets offerts, en DEUX requêtes —
  # le menu s'ouvre sur une ligne, il ne doit pas en coûter une par projet.
  def listes_rangees
    sets = Tool.enabled.where(kind: "todoset", project_id: projects.map(&:id)).pluck(:root_recording_id)
    listes = Recording.active.where(recordable_type: "Todolist", parent_id: sets)
                      .without_loose_todolist.order(:position, :created_at).to_a
    groupes = Recording.active.where(recordable_type: "TodoGroup", parent_id: listes.map(&:id))
                       .order(:position, :created_at).group_by(&:parent_id)
    listes.group_by(&:bucket_id).transform_values do |ls|
      ls.map { |l| [ l, groupes.fetch(l.id, []) ] }
    end
  end
end
