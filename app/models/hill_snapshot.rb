# v2 : la page de discussion d'un instantané du Hill Chart
# (`HillChartSnapshotsController#show` en v1, ISC-142/145), pour l'app React :
# la colline telle qu'elle était, l'auteur, la note, puis le fil (commentaires,
# boosts, abonnés) de la spine.
#
# Aucune règle d'accès n'est réécrite ici :
#   · le projet arrive déjà résolu dans `Project.openable_by` de SON hub ;
#   · l'instantané doit vivre sous LE todoset que lisent les pages React
#     (`ProjectTasks#todoset` : outil Tâches activé et offert par le hub) ;
#     sinon RecordNotFound, et l'appelant garde la v1.
#   · les commentaires s'écrivent par la spine (`POST /recordings/:id/comments`).
class HillSnapshot < ProjectHill
  attr_reader :snapshot

  def initialize(user, project, snapshot_id)
    super(user, project)
    raise ActiveRecord::RecordNotFound unless todoset

    @snapshot = Recording.where(bucket: project, recordable_type: "HillChartSnapshot", parent_id: todoset.id)
                           .where(status: %w[active archived])
                           .includes(:creator, recordable: :rich_text_note).find(snapshot_id)
  end

  def as_json(*)
    all = todoset.children.where(recordable_type: "Todolist").includes(:recordable).index_by(&:id)
    nb = Recording.active.where(parent_id: snapshot.id, recordable_type: "Comment").count
    {
      project: {
        id: project.id, name: project.name, hub_id: project.hub_id,
        archived: project.status == "archived", writable: project.writable_by?(user)
      },
      todoset: { id: todoset.id, title: todoset.title },
      snapshot: snapshot_json(snapshot, all, snapshot.id => nb),
      **thread(snapshot, user)
    }
  end
end
