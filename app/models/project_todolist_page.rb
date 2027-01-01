# v2 : la page d'une liste de tâches (`todolists#show` en v1), pour l'app React.
#
# Elle hérite de l'onglet Tâches (`ProjectTasks`) tout ce qui touche aux
# lignes : la même forme de liste, de groupe et de tâche, les mêmes décomptes.
# Aucune règle d'accès n'est réécrite ici :
#   · le projet se résout comme l'onglet (`ProjectTasks.trouver`), et la
#     liste doit être une liste ORDINAIRE de SON outil Tâches (pas la liste
#     système des tâches libres), active ou archivée ; ailleurs, 404 ;
#   · « lecture seule » = `Project#read_only_for?`, comme l'onglet ;
#   · les gestes (renommer, cocher, ajouter, archiver, commenter, suivre)
#     passent par les portes existantes de l'API, avec le hub du projet.
class ProjectTodolistPage < ProjectTasks
  include RecordingThread

  attr_reader :list_recording

  def initialize(user, project, list_id)
    super(user, project)
    raise ActiveRecord::RecordNotFound unless todoset

    @list_recording = todoset.children.where(recordable_type: "Todolist", status: %w[active archived])
                              .without_loose_todolist.includes(:creator, recordable: :rich_text_description)
                              .find(list_id)
    raise ActiveRecord::RecordNotFound if collective? && !LibraryAccess.open_carrier?(user, @list_recording)
  end

  def as_json(*)
    single_reading = project.read_only_for?(user)
    l = list_recording
    description = l.recordable.description
    content = rows
    {
      date: Date.current.iso8601,
      project: {
        id: project.id, name: (collective? ? todoset.title : project.name), hub_id: project.hub_id,
        archived: project.status == "archived", read_only: single_reading, collective: collective?,
        # `writable` : ce que lisent les blocs partagés du fil (suivre, commenter).
        writable: !single_reading
      },
      # For whoever writes: the people a task of the list can be assigned to, and
      # the other lists of the tool this list can become a group of.
      todoset: { id: todoset.id, title: todoset.title, people: people,
                 other_lists: (single_reading ? [] : other_lists) },
      list: content.merge(
        status: l.status,
        author: person(l.creator),
        created_at: l.created_at.iso8601,
        description_html: html(description, "h1" => "h2")
      ),
      files: (files if collective?),
      fraction: { done: content[:completed].size, total: @total },
      **thread(l, user),
      edit: (single_reading ? nil : { description_editable: readable_description?(description), description_source_html: (html_source_with_attachments(description) if readable_description?(description)) })
    }
  end

  private

  # Comme la description d'un projet (`ProjectSettings`) : l'éditeur ne la reprend
  # que s'il sait la relire, fichiers joints compris (un tableau ne passe pas).
  def other_lists
    lists = todoset.children.where(recordable_type: "Todolist").active.without_loose_todolist
    lists = LibraryAccess.without_closed(lists, user) if collective?
    lists.where.not(id: list_recording.id).order(:position, :created_at).map { { id: _1.id, title: _1.title } }
  end

  # Whom a to-do of THIS list can go to: a restricted list offers only its readers.
  def people
    return super unless collective?
    return [] if project.read_only_for?(user)

    list_recording.assignable_users.map { |u| { id: u.id, name: u.display_name } }.sort_by { _1[:name].to_s.downcase }
  end

  def files
    list_recording.recordable.files.attachments.includes(:blob).order(:created_at, :id).map do |f|
      { id: f.id, name: f.filename.to_s, size: f.byte_size, type: f.content_type.to_s, added_at: f.created_at.iso8601,
        url: Rails.application.routes.url_helpers.rails_blob_path(f, disposition: "attachment", only_path: true) }
    end
  end

  def readable_description?(description) = RichEditor.readable_back_with_attachments?(description)

  # La liste, ses groupes et leurs tâches, au format de l'onglet Tâches.
  def rows
    groups = Recording.where(recordable_type: "TodoGroup", parent_id: list_recording.id).active.order(:position, :created_at).to_a
    containers = [ list_recording.id ] + groups.map(&:id)
    tasks = Recording.where(recordable_type: "Todo", parent_id: containers).active
                      .order(:position, :created_at).includes(recordable: PRELOADED).to_a
    ids = tasks.map(&:id)
    @subtasks = Recording.subtask_counts_for(ids)
    @comment_rows = Recording.comment_counts_for(ids)
    @total = tasks.size
    @access = collective? ? TodolistAudience.groups_by_list([ list_recording.id ]) : {}
    list(list_recording, groups, tasks.group_by(&:parent_id), false)
  end
end
