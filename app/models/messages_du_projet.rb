# v2 : l'onglet « Messages » d'un projet, le tableau de messages
# (`MessageBoardsController#show` en v1), pour l'app React.
#
# Aucune règle d'accès n'est réécrite ici :
#   · le projet s'ouvre s'il est dans `Project.openable_by` de SON hub, comme
#     l'écran v1 (`visible_recording!` résout le tableau dans
#     `openable_recordings`) : membre, `all_access`, admin du hub, ou projet
#     simplement lisible du hub (jamais une session Academy fermée) ;
#   · on n'écrit que là où `Project#writable_by?` le dit. Un projet archivé
#     garde « Nouveau message », comme en v1 : seul son chat se fige
#     (décision du 2026-10-07) ; `archived` ne sert qu'à l'affichage ;
#   · l'outil éteint par le hub ou par le projet ne se montre pas
#     (`Tool.visible`).
# La liste est celle de l'écran v1 : les messages actifs du tableau, épinglés à
# part (tri d'épinglage), les autres dans l'un des trois tris (le plus récent par défaut), filtrables
# par texte (`q`), les
# catégories du référentiel du projet (amorcé comme en v1) et « Continuer la
# rédaction » (MES brouillons qui visent ce tableau, `drafts/_continue_writing`).
# Un projet peut porter plusieurs tableaux : `tableaux` les liste tous, et
# `tableau_id` en choisit un parmi eux (le premier des onglets sinon).
class MessagesDuProjet
  EXTRAIT_MAX = 160
  EXTRAIT_BROUILLON_MAX = 90

  # Un `tableau_id` qui n'est pas l'un des tableaux visibles du projet.
  class TableauInconnu < StandardError; end

  attr_reader :user, :projet, :hub

  # `q` : le « Filtrer… » de la v1, un filtre de VUE (le titre ET le corps, accents ignorés) ; `tri` : l'un des trois
  # tris de `MessageBoardTri` (le plus récent sinon). Les épinglés restent en tête, filtrés comme le reste.
  def initialize(user, projet, hub, tableau_id: nil, q: nil, tri: nil)
    @user = user
    @projet = projet
    @hub = hub
    @q = q.is_a?(String) ? q.strip.presence : nil
    @tri = MessageBoardTri.normaliser(tri)
    @tableau_id = tableau_id.presence
    raise TableauInconnu if @tableau_id && tableau.nil?
  end

  def as_json(*)
    {
      projet: {
        id: projet.id, name: projet.name, hub_id: projet.hub_id,
        archived: projet.status == "archived",
        writable: projet.writable_by?(user)
      },
      outils: { taches: racine("todoset")&.id, documents: racine("vault")&.id },
      tableaux: tableaux.map { |t| { id: t.id, title: t.title } },
      tableau: tableau && { id: tableau.id, title: tableau.title },
      brouillons: brouillons,
      categories: categories.map { |c| { id: c.id, label: c.label } },
      messages: messages
    }
  end

  # Les tableaux visibles du projet, dans l'ordre des onglets (aussi la porte
  # de la page d'un message, `MessageDuProjet`).
  def tableaux = @tableaux ||= racines("message_board")

  private

  def outils
    @outils ||= projet.tools.visible(hub).tab_ordered.includes(:root_recording).to_a
  end

  # Les racines actives des outils visibles de ce type, dans l'ordre des onglets.
  def racines(kind)
    outils.select { |t| t.kind == kind && t.root_recording&.status == "active" }.map(&:root_recording).uniq
  end

  def racine(kind) = racines(kind).first

  def tableau
    return @tableau if defined?(@tableau)

    @tableau = @tableau_id ? tableaux.find { |t| t.id.to_s == @tableau_id.to_s } : tableaux.first
  end

  def categories
    return [] unless tableau

    @categories ||= begin
      amorcer_categories
      MessageCategory.where(bucket: projet).ordered.to_a
    end
  end

  # Deux premières ouvertures simultanées peuvent amorcer ensemble : la seconde
  # bute sur l'unicité du nom, et le référentiel posé par la première suffit.
  def amorcer_categories
    MessageCategory.seed_defaults!(projet)
  rescue ActiveRecord::RecordNotUnique => e
    Rails.logger.info("[messages_du_projet] amorce concurrente des catégories du projet #{projet.id} : #{e.class}")
    nil
  end

  # « Continuer la rédaction » : mes brouillons visant ce tableau, dans ce hub,
  # le plus récent d'abord. Jamais ceux d'un autre.
  def brouillons
    return [] unless tableau

    user.drafts.where(hub: hub).bound_for(tableau).with_rich_text_body.order(updated_at: :desc, id: :desc).map do |d|
      { id: d.id, title: d.title.presence, publish_at: d.publish_at&.iso8601,
        extrait: d.body.to_plain_text.to_s.squish.truncate(EXTRAIT_BROUILLON_MAX).presence }
    end
  end

  def messages
    return [] unless tableau

    base = tableau.children.where(recordable_type: "Message").active
    # Passé en sous-requête plutôt qu'en jointure, sinon le `DISTINCT` de `search` se disputerait avec le tri
    # « dernier commentaire », qui trie sur une expression absente du SELECT (comme la v1).
    base = base.where(id: Recording.search(@q).select(:id)) if @q
    lignes = MessageBoardTri.trier(base, @tri).includes(:creator, recordable: [ :message_category, :rich_text_body ]).to_a
    ids = lignes.map(&:id)
    commentaires = Recording.where(parent_id: ids, recordable_type: "Comment").active.group(:parent_id).count
    lus = Read.where(user: user, recording_id: ids).pluck(:recording_id).to_set
    epingles, autres = lignes.partition { |r| r.recordable.pinned? }
    (epingles.sort_by { |r| r.recordable.pinned_at } + autres)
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
