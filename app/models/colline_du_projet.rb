# v2 : le Hill Chart d'un projet (`hill_charts/*` et le tableau de bord de
# `todosets/show` en v1), pour l'app React.
#
# Aucune règle n'est réécrite :
#   · le projet se résout comme l'onglet Tâches (`TachesDuProjet.trouver`) ;
#   · les listes suivies viennent de `HillChartSnapshot.tracked_lists`, une mise
#     à jour s'enregistre par `HillChartSnapshot.record!` (la porte de l'écran
#     v1), le suivi d'une liste par `Todolist#track_on_hill!` ;
#   · « lecture seule » = `Project#read_only_for?`, comme l'onglet.
class CollineDuProjet < TachesDuProjet
  include FilDuRecording

  def as_json(*)
    {
      date: Date.current.iso8601,
      projet: {
        id: projet.id, name: projet.name, hub_id: projet.hub_id,
        archived: projet.status == "archived", read_only: projet.read_only_for?(user)
      },
      todoset: { id: todoset.id, title: todoset.title },
      listes: listes.map { |l| liste_json(l) },
      instantanes: instantanes,
      abonnes: todoset.subscriptions.includes(:user).filter_map { |s| personne(s.user) },
      personnes: projet.assignable_users.map { |u| personne(u) }
    }
  end

  # Les listes ordinaires, actives, du todoset (la liste système des tâches
  # libres n'en est pas une), suivies ou non : l'écran des réglages les offre.
  def listes
    @listes ||= todoset.children.where(recordable_type: "Todolist").without_loose_todolist
                       .active.includes(:recordable).order(:position, :created_at).to_a
  end

  # Une liste du todoset, active, ordinaire ; sinon RecordNotFound.
  def liste!(id)
    listes.find { |l| l.id == id.to_i } or raise ActiveRecord::RecordNotFound
  end

  private

  def liste_json(l)
    {
      id: l.id, title: l.title, suivie: l.recordable.tracked_on_hill?,
      position: l.recordable.hill_position.to_i, couleur: l.recordable.hill_color_or_default
    }
  end

  # Du plus récent au plus ancien ; chaque point se relit sur la liste, même
  # retirée du suivi depuis (l'historique reste fidèle, comme en v1).
  def instantanes
    toutes = todoset.children.where(recordable_type: "Todolist").includes(:recordable).index_by(&:id)
    vues = todoset.children.where(recordable_type: "HillChartSnapshot").active
                  .includes(:creator, recordable: :rich_text_note).order(created_at: :desc).to_a
    # Un seul count groupé pour tous les instantanés (comme `Recording#comments`).
    nb_commentaires = Recording.active.where(parent_id: vues.map(&:id), recordable_type: "Comment").group(:parent_id).count
    vues.map { |s| instantane_json(s, toutes, nb_commentaires) }
  end

  protected

  # Un instantané, tel que la colline et sa page de discussion le rendent.
  def instantane_json(s, toutes, nb_commentaires)
    {
      id: s.id,
      created_at: s.created_at.iso8601,
      auteur: personne(s.creator),
      note_html: html(s.recordable.note, "h1" => "h3", "h2" => "h3"),
      commentaires: nb_commentaires.fetch(s.id, 0),
      points: s.recordable.positions.filter_map do |liste_id, position|
        l = toutes[liste_id.to_i]
        l && { liste_id: l.id, title: l.title, couleur: l.recordable.hill_color_or_default, position: position.to_i.clamp(0, 100) }
      end
    }
  end
end
