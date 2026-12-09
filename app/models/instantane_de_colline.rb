# v2 : la page de discussion d'un instantané du Hill Chart
# (`HillChartSnapshotsController#show` en v1, ISC-142/145), pour l'app React :
# la colline telle qu'elle était, l'auteur, la note, puis le fil (commentaires,
# boosts, abonnés) de la spine.
#
# Aucune règle d'accès n'est réécrite ici :
#   · le projet arrive déjà résolu dans `Project.openable_by` de SON hub ;
#   · l'instantané doit vivre sous LE todoset que lisent les pages React
#     (`TachesDuProjet#todoset` : outil Tâches activé et offert par le hub) ;
#     sinon RecordNotFound, et l'appelant garde la v1.
#   · les commentaires s'écrivent par la spine (`POST /recordings/:id/comments`).
class InstantaneDeColline < CollineDuProjet
  attr_reader :instantane

  def initialize(user, projet, instantane_id)
    super(user, projet)
    raise ActiveRecord::RecordNotFound unless todoset

    @instantane = Recording.where(bucket: projet, recordable_type: "HillChartSnapshot", parent_id: todoset.id)
                           .where(status: %w[active archived])
                           .includes(:creator, recordable: :rich_text_note).find(instantane_id)
  end

  def as_json(*)
    toutes = todoset.children.where(recordable_type: "Todolist").includes(:recordable).index_by(&:id)
    nb = Recording.active.where(parent_id: instantane.id, recordable_type: "Comment").count
    {
      projet: {
        id: projet.id, name: projet.name, hub_id: projet.hub_id,
        archived: projet.status == "archived", writable: projet.writable_by?(user)
      },
      todoset: { id: todoset.id, title: todoset.title },
      instantane: instantane_json(instantane, toutes, instantane.id => nb),
      **fil(instantane, user)
    }
  end
end
