# v2 : l'onglet « Messages » d'un projet, le tableau de messages
# (`MessageBoardsController#show` en v1), pour l'app React.
#
# Aucune règle d'accès n'est réécrite ici :
#   · le projet s'ouvre s'il est dans `Project.openable_by` de SON hub, comme
#     l'écran v1 (`visible_recording!` résout le tableau dans
#     `openable_recordings`) : membre, `all_access`, admin du hub, ou projet
#     simplement lisible du hub (jamais une session Academy fermée) ;
#   · on n'écrit que là où `Project#writable_by?` le dit, et jamais dans un
#     projet archivé (« Nouveau message » n'est pas proposé) ;
#   · l'outil éteint par le hub ou par le projet ne se montre pas
#     (`Tool.visible`).
# La liste est celle de l'écran v1 : les messages actifs du tableau, épinglés à
# part (tri d'épinglage), les autres du plus récent au plus ancien, et les
# catégories du référentiel du projet (amorcé comme en v1).
class MessagesDuProjet
  EXTRAIT_MAX = 160

  attr_reader :user, :projet, :hub

  def initialize(user, projet, hub)
    @user = user
    @projet = projet
    @hub = hub
  end

  def as_json(*)
    {
      projet: {
        id: projet.id, name: projet.name, hub_id: projet.hub_id,
        archived: projet.status == "archived",
        writable: ecrivable?
      },
      outils: { taches: racine("todoset")&.id, documents: racine("vault")&.id },
      tableau: tableau && { id: tableau.id, title: tableau.title },
      categories: categories.map { |c| { id: c.id, label: c.label } },
      messages: messages
    }
  end

  private

  def ecrivable? = projet.status != "archived" && projet.writable_by?(user)

  def outils
    @outils ||= projet.tools.visible(hub).tab_ordered.includes(:root_recording).to_a
  end

  # Le premier outil visible de ce type, dans l'ordre des onglets du projet.
  def racine(kind)
    outils.find { |t| t.kind == kind && t.root_recording&.status == "active" }&.root_recording
  end

  def tableau
    return @tableau if defined?(@tableau)

    @tableau = racine("message_board")
  end

  def categories
    @categories ||= begin
      MessageCategory.seed_defaults!(projet) if tableau
      tableau ? MessageCategory.where(bucket: projet).ordered.to_a : []
    end
  end

  def messages
    return [] unless tableau

    lignes = tableau.children.where(recordable_type: "Message").active
                    .includes(:creator, recordable: [ :message_category, :rich_text_body ]).to_a
    ids = lignes.map(&:id)
    commentaires = Recording.where(parent_id: ids, recordable_type: "Comment").active.group(:parent_id).count
    lus = Read.where(user: user, recording_id: ids).pluck(:recording_id).to_set
    epingles, autres = lignes.partition { |r| r.recordable.pinned? }
    (epingles.sort_by { |r| r.recordable.pinned_at } + autres.sort_by { |r| [ -r.created_at.to_f, -r.id ] })
      .map { |r| ligne(r, commentaires[r.id].to_i, lus.include?(r.id)) }
  end

  def ligne(recording, commentaires, lu)
    message = recording.recordable
    categorie = message.message_category
    # Un message d'avant le référentiel garde sa valeur libre (`category_label`).
    libelle = message.category_label.presence
    {
      id: recording.id,
      title: recording.title,
      category: libelle && { id: categorie&.id, label: libelle },
      auteur: recording.creator && { id: recording.creator.id, name: recording.creator.display_name },
      created_at: recording.created_at.iso8601,
      extrait: message.body.to_plain_text.to_s.squish.truncate(EXTRAIT_MAX).presence,
      commentaires: commentaires,
      epingle: message.pinned?,
      lu: lu
    }
  end
end
