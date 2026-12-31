# v2 : le tableau de cartes d'un projet (`card_tables#show`, `card_columns#show`
# et `cards#show` en v1), pour l'app React. Une seule classe, trois lectures :
# le tableau, une colonne (Pas maintenant, Terminé), une carte.
#
# Aucune règle d'accès n'est réécrite ici :
#   · le projet arrive déjà résolu dans `Project.openable_by` de SON hub (le
#     contrôleur, comme l'onglet Tâches) ;
#   · le tableau doit être la racine d'un outil « tableau de cartes » actif du
#     projet ; une colonne ou une carte hors de ce tableau, ou à la corbeille,
#     répond 404 ;
#   · l'écriture n'est offerte que là où `Project#writable_by?` le dit, comme
#     `lecture_seule?` en v1 ; les gestes eux-mêmes passent par les portes
#     existantes (`/card_tables/:id/columns`, `/card_columns/:id`, `/cards/:id`,
#     `/recordings/:id/column`, `/recordings/:id/subtasks`, la spine), où le
#     modèle refuse encore.
#
# Les corps riches sortent en HTML RENDU par ActionText (donc assaini).
class ProjectCardTable
  include RecordingThread

  attr_reader :user, :projet, :hub

  def initialize(user, project, hub)
    @user = user
    @projet = project
    @hub = hub
  end

  # ── Le tableau ──────────────────────────────────────────────────────────────
  def tableau(id)
    table = racine(id)
    columns = table.children.where(recordable_type: "CardColumn").active.order(:position, :created_at)
                    .includes(:recordable).to_a
    cards = Recording.where(recordable_type: "Card", parent_id: columns.map(&:id)).active
                      .order(:position, :created_at).includes(recordable: :assignees).to_a
    subtasks = Recording.subtask_counts_for(cards.map(&:id))
    archived = table.children.where(recordable_type: "CardColumn", status: "archived").order(:archived_at, :id).includes(:recordable).to_a
    reopened_cards = cards_restored_by_reopening(archived)
    folded = ColumnCollapse.where(user_id: user.id, recording_id: columns.map(&:id)).pluck(:recording_id).to_set
    watchers = Subscription.where(subscribable_type: "Recording", subscribable_id: columns.map(&:id)).includes(:user).group_by(&:subscribable_id)
    by_column = cards.group_by(&:parent_id)

    {
      date: Date.current.iso8601,
      projet: project_json,
      tableau: { id: table.id, title: table.title },
      colonnes: columns.map do |c|
        column_json(c, repliees: folded, guetteurs: watchers).merge(
          cartes: (by_column[c.id] || []).map { |r| summary_card(r, subtasks) }
        )
      end,
      archivees: archived.size,
      colonnes_archivees: archived.map { archived_column_json(_1, reopened_cards[_1.id] || 0) },
      couleurs: CardColumn::COLORS,
      personnes: personnes
    }
  end

  # ── Une colonne (page propre de Pas maintenant et de Terminé) ───────────────
  def colonne(id)
    col = Recording.where(bucket_id: projet.id, recordable_type: "CardColumn").active.find(id)
    table = racine(col.parent_id)
    cards = col.children.where(recordable_type: "Card").active.order(:position, :created_at)
                .includes(:creator, recordable: :assignees).to_a
    subtasks = Recording.subtask_counts_for(cards.map(&:id))
    watchers = Subscription.where(subscribable_type: "Recording", subscribable_id: col.id).includes(:user).group_by(&:subscribable_id)
    {
      date: Date.current.iso8601,
      projet: project_json,
      tableau: { id: table.id, title: table.title },
      colonne: column_json(col, repliees: Set.new, guetteurs: watchers).merge(
        cartes: cards.map do |r|
          summary_card(r, subtasks).merge(
            auteur: personne(r.creator),
            # Le jour d'achèvement : une carte sans completed_at retombe sur sa dernière mise à jour.
            termine_le: (r.recordable.completed_at || r.updated_at).iso8601
          )
        end
      ),
      **fil(col, user)
    }
  end

  # ── Une carte ───────────────────────────────────────────────────────────────
  def carte(id)
    rec = Recording.where(bucket_id: projet.id, recordable_type: "Card").where.not(status: "trashed")
                   .includes(:creator, recordable: [ :assignees, :rich_text_content ]).find(id)
    column = rec.parent
    raise ActiveRecord::RecordNotFound unless column&.recordable_type == "CardColumn" && column.status != "trashed"

    table = racine(column.parent_id)
    c = rec.recordable
    columns = table.children.where(recordable_type: "CardColumn").active.order(:position, :created_at).includes(:recordable)
    {
      date: Date.current.iso8601,
      projet: project_json,
      tableau: { id: table.id, title: table.title },
      colonne: { id: column.id, name: column.recordable.display_name },
      carte: {
        id: rec.id, title: rec.title, status: rec.status, due_on: c.due_on&.iso8601,
        on_hold: c.on_hold?, done: c.done?, completed_at: c.completed_at&.iso8601,
        auteur: personne(rec.creator), created_at: rec.created_at.iso8601,
        assignees: c.assignees.map { personne(_1) },
        content_html: html(c.content, "h1" => "h2"),
        content_editable: editable_source_with_attachments?(c.content),
        content_source_html: (html_source_with_attachments(c.content) if editable_source_with_attachments?(c.content))
      },
      destinations: columns.flat_map do |col|
        k = col.recordable
        base = [ { value: col.id.to_s, label: k.display_name } ]
        base << { value: "#{col.id}:hold", label: "#{k.display_name} : en attente" } if k.on_hold_enabled
        base
      end,
      position: rec.parent_id.to_s + (c.on_hold? ? ":hold" : ""),
      sous_taches: subtasks_of(rec),
      evenements: evenements(rec),
      **fil(rec, user),
      personnes: personnes
    }
  end

  private

  def writable? = projet.writable_by?(user)

  def project_json
    {
      id: projet.id, name: projet.name, hub_id: projet.hub_id, archived: projet.status == "archived",
      read_only: projet.read_only_for?(user), writable: writable?
    }
  end

  # Le tableau, racine d'un outil « card_table » actif et offert par le hub.
  def racine(id)
    roots = projet.tools.enabled.where(kind: "card_table").includes(:root_recording).filter_map do |t|
      t.root_recording if Tool.hub_offers?("card_table", projet.hub)
    end
    table = Recording.where(bucket_id: projet.id, recordable_type: "CardTable").where.not(status: "trashed").find(id)
    raise ActiveRecord::RecordNotFound unless roots.any? { _1.id == table.id }

    table
  end

  def column_json(c, repliees:, guetteurs:)
    k = c.recordable
    {
      id: c.id, kind: k.kind, name: k.display_name, title: c.title, color: k.color,
      on_hold_enabled: k.on_hold_enabled, renamable: k.renamable?, removable: k.removable?,
      holdable: k.holdable?, collapsible: k.collapsible?, collapsed: k.collapsible? && repliees.include?(c.id),
      guetteurs: (guetteurs[c.id] || []).filter_map { personne(_1.user) },
      guette: (guetteurs[c.id] || []).any? { _1.user_id == user.id }
    }
  end

  # Les cartes que « Rouvrir » ramène avec chaque colonne rangée : celles archivées
  # AU MÊME instant qu'elle (`restore_with_children!`), pas une carte rangée seule
  # avant. Une seule requête pour toutes les colonnes.
  def cards_restored_by_reopening(columns)
    return {} if columns.empty?

    at_time = columns.to_h { [ _1.id, _1.archived_at ] }
    account = Hash.new(0)
    Recording.where(parent_id: at_time.keys, recordable_type: "Card", status: "archived").pluck(:parent_id, :archived_at).each do |parent_id, a|
      account[parent_id] += 1 if a.present? && a == at_time[parent_id]
    end
    account
  end

  # Une colonne rangée : de quoi la reconnaître et la rouvrir (`POST
  # /recordings/:id/restore` la ramène avec ses cartes, d'un même rangement).
  def archived_column_json(c, cards)
    {
      id: c.id, name: c.recordable.display_name, color: c.recordable.color,
      archived_at: c.archived_at&.iso8601,
      cartes: cards
    }
  end

  def summary_card(r, subtasks)
    c = r.recordable
    {
      id: r.id, title: r.title, due_on: c.due_on&.iso8601, on_hold: c.on_hold?,
      completed_at: c.completed_at&.iso8601,
      sous_taches: subtasks[r.id],
      assignees: c.assignees.map { personne(_1) }
    }
  end

  def subtasks_of(rec)
    rec.children.where(recordable_type: "Todo").active.order(:position, :created_at).includes(recordable: :assignees).map do |s|
      t = s.recordable
      { id: s.id, title: s.title, completed: t.completed?, due_on: t.due_on&.iso8601, assignees: t.assignees.map { personne(_1) } }
    end
  end

  # Les déplacements et autres traces datées de la carte, mêlés aux commentaires
  # côté écran (le fil de la v1 : `Recording#thread`).
  def evenements(rec)
    rec.events.where.not(action: "commented").includes(:actor).order(:created_at).map do |e|
      { id: e.id, auteur: personne(e.actor), created_at: e.created_at.iso8601, action: e.action, colonne: e.details.to_h["column"] }
    end
  end

  # Qui peut être assigné : les personnes du projet que l'API accepte.
  def personnes
    return [] unless writable?

    allowed = projet.assignable_users.pluck(:id).to_set
    projet.people_candidates.select { allowed.include?(_1.id) }.map { personne(_1) }
  end
end
