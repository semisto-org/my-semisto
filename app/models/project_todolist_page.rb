# v2 : la page d'une liste de tâches (`todolists#show` en v1), pour l'app React.
#
# Elle hérite de l'onglet Tâches (`TachesDuProjet`) tout ce qui touche aux
# lignes : la même forme de liste, de groupe et de tâche, les mêmes décomptes.
# Aucune règle d'accès n'est réécrite ici :
#   · le projet se résout comme l'onglet (`TachesDuProjet.trouver`), et la
#     liste doit être une liste ORDINAIRE de SON outil Tâches (pas la liste
#     système des tâches libres), active ou archivée ; ailleurs, 404 ;
#   · « lecture seule » = `Project#read_only_for?`, comme l'onglet ;
#   · les gestes (renommer, cocher, ajouter, archiver, commenter, suivre)
#     passent par les portes existantes de l'API, avec le hub du projet.
class ProjectTodolistPage < TachesDuProjet
  include FilDuRecording

  attr_reader :liste_recording

  def initialize(user, projet, liste_id)
    super(user, projet)
    raise ActiveRecord::RecordNotFound unless todoset

    @liste_recording = todoset.children.where(recordable_type: "Todolist", status: %w[active archived])
                              .without_loose_todolist.includes(:creator, recordable: :rich_text_description)
                              .find(liste_id)
  end

  def as_json(*)
    lecture_seule = projet.read_only_for?(user)
    l = liste_recording
    description = l.recordable.description
    contenu = lignes
    {
      date: Date.current.iso8601,
      projet: {
        id: projet.id, name: (collectif? ? todoset.title : projet.name), hub_id: projet.hub_id,
        archived: projet.status == "archived", read_only: lecture_seule, collectif: collectif?,
        # `writable` : ce que lisent les blocs partagés du fil (suivre, commenter).
        writable: !lecture_seule
      },
      # For whoever writes: the people a task of the list can be assigned to, and
      # the other lists of the tool this list can become a group of.
      todoset: { id: todoset.id, title: todoset.title, personnes: personnes,
                 autres_listes: (lecture_seule ? [] : autres_listes) },
      liste: contenu.merge(
        status: l.status,
        auteur: personne(l.creator),
        created_at: l.created_at.iso8601,
        description_html: html(description, "h1" => "h2")
      ),
      fraction: { done: contenu[:terminees].size, total: @total },
      **fil(l, user),
      edit: (lecture_seule ? nil : { description_editable: description_relisible?(description), description_source_html: (source_html_avec_pieces(description) if description_relisible?(description)) })
    }
  end

  private

  # Comme la description d'un projet (`ReglagesDuProjet`) : l'éditeur ne la reprend
  # que s'il sait la relire, fichiers joints compris (un tableau ne passe pas).
  def autres_listes
    todoset.children.where(recordable_type: "Todolist").active.without_loose_todolist
           .where.not(id: liste_recording.id).order(:position, :created_at).map { { id: _1.id, title: _1.title } }
  end

  def description_relisible?(description) = EditeurRiche.relisible_avec_pieces?(description)

  # La liste, ses groupes et leurs tâches, au format de l'onglet Tâches.
  def lignes
    groupes = Recording.where(recordable_type: "TodoGroup", parent_id: liste_recording.id).active.order(:position, :created_at).to_a
    conteneurs = [ liste_recording.id ] + groupes.map(&:id)
    taches = Recording.where(recordable_type: "Todo", parent_id: conteneurs).active
                      .order(:position, :created_at).includes(recordable: PRECHARGE).to_a
    ids = taches.map(&:id)
    @sous_taches = Recording.subtask_counts_for(ids)
    @commentaires = Recording.comment_counts_for(ids)
    @total = taches.size
    liste(liste_recording, groupes, taches.group_by(&:parent_id), false)
  end
end
