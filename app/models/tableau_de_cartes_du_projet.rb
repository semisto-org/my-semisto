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
class TableauDeCartesDuProjet
  include FilDuRecording

  attr_reader :user, :projet, :hub

  def initialize(user, projet, hub)
    @user = user
    @projet = projet
    @hub = hub
  end

  # ── Le tableau ──────────────────────────────────────────────────────────────
  def tableau(id)
    table = racine(id)
    colonnes = table.children.where(recordable_type: "CardColumn").active.order(:position, :created_at)
                    .includes(:recordable).to_a
    cartes = Recording.where(recordable_type: "Card", parent_id: colonnes.map(&:id)).active
                      .order(:position, :created_at).includes(recordable: :assignees).to_a
    sous_taches = Recording.subtask_counts_for(cartes.map(&:id))
    archivees = table.children.where(recordable_type: "CardColumn", status: "archived").order(:archived_at, :id).includes(:recordable).to_a
    cartes_rouvertes = cartes_que_rouvrir_ramene(archivees)
    repliees = ColumnCollapse.where(user_id: user.id, recording_id: colonnes.map(&:id)).pluck(:recording_id).to_set
    guetteurs = Subscription.where(subscribable_type: "Recording", subscribable_id: colonnes.map(&:id)).includes(:user).group_by(&:subscribable_id)
    par_colonne = cartes.group_by(&:parent_id)

    {
      date: Date.current.iso8601,
      projet: projet_json,
      tableau: { id: table.id, title: table.title },
      colonnes: colonnes.map do |c|
        colonne_json(c, repliees: repliees, guetteurs: guetteurs).merge(
          cartes: (par_colonne[c.id] || []).map { |r| carte_resume(r, sous_taches) }
        )
      end,
      archivees: archivees.size,
      colonnes_archivees: archivees.map { colonne_archivee_json(_1, cartes_rouvertes[_1.id] || 0) },
      couleurs: CardColumn::COLORS,
      personnes: personnes
    }
  end

  # ── Une colonne (page propre de Pas maintenant et de Terminé) ───────────────
  def colonne(id)
    col = Recording.where(bucket_id: projet.id, recordable_type: "CardColumn").active.find(id)
    table = racine(col.parent_id)
    cartes = col.children.where(recordable_type: "Card").active.order(:position, :created_at)
                .includes(:creator, recordable: :assignees).to_a
    sous_taches = Recording.subtask_counts_for(cartes.map(&:id))
    guetteurs = Subscription.where(subscribable_type: "Recording", subscribable_id: col.id).includes(:user).group_by(&:subscribable_id)
    {
      date: Date.current.iso8601,
      projet: projet_json,
      tableau: { id: table.id, title: table.title },
      colonne: colonne_json(col, repliees: Set.new, guetteurs: guetteurs).merge(
        cartes: cartes.map do |r|
          carte_resume(r, sous_taches).merge(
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
    colonne = rec.parent
    raise ActiveRecord::RecordNotFound unless colonne&.recordable_type == "CardColumn" && colonne.status != "trashed"

    table = racine(colonne.parent_id)
    c = rec.recordable
    colonnes = table.children.where(recordable_type: "CardColumn").active.order(:position, :created_at).includes(:recordable)
    {
      date: Date.current.iso8601,
      projet: projet_json,
      tableau: { id: table.id, title: table.title },
      colonne: { id: colonne.id, name: colonne.recordable.display_name },
      carte: {
        id: rec.id, title: rec.title, status: rec.status, due_on: c.due_on&.iso8601,
        on_hold: c.on_hold?, done: c.done?, completed_at: c.completed_at&.iso8601,
        auteur: personne(rec.creator), created_at: rec.created_at.iso8601,
        assignees: c.assignees.map { personne(_1) },
        content_html: html(c.content, "h1" => "h2"),
        content_editable: source_editable_avec_pieces?(c.content),
        content_source_html: (source_html_avec_pieces(c.content) if source_editable_avec_pieces?(c.content))
      },
      destinations: colonnes.flat_map do |col|
        k = col.recordable
        base = [ { value: col.id.to_s, label: k.display_name } ]
        base << { value: "#{col.id}:hold", label: "#{k.display_name} : en attente" } if k.on_hold_enabled
        base
      end,
      position: rec.parent_id.to_s + (c.on_hold? ? ":hold" : ""),
      sous_taches: sous_taches_de(rec),
      evenements: evenements(rec),
      **fil(rec, user),
      personnes: personnes
    }
  end

  private

  def writable? = projet.writable_by?(user)

  def projet_json
    {
      id: projet.id, name: projet.name, hub_id: projet.hub_id, archived: projet.status == "archived",
      read_only: projet.read_only_for?(user), writable: writable?
    }
  end

  # Le tableau, racine d'un outil « card_table » actif et offert par le hub.
  def racine(id)
    racines = projet.tools.enabled.where(kind: "card_table").includes(:root_recording).filter_map do |t|
      t.root_recording if Tool.hub_offers?("card_table", projet.hub)
    end
    table = Recording.where(bucket_id: projet.id, recordable_type: "CardTable").where.not(status: "trashed").find(id)
    raise ActiveRecord::RecordNotFound unless racines.any? { _1.id == table.id }

    table
  end

  def colonne_json(c, repliees:, guetteurs:)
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
  def cartes_que_rouvrir_ramene(colonnes)
    return {} if colonnes.empty?

    quand = colonnes.to_h { [ _1.id, _1.archived_at ] }
    compte = Hash.new(0)
    Recording.where(parent_id: quand.keys, recordable_type: "Card", status: "archived").pluck(:parent_id, :archived_at).each do |parent_id, a|
      compte[parent_id] += 1 if a.present? && a == quand[parent_id]
    end
    compte
  end

  # Une colonne rangée : de quoi la reconnaître et la rouvrir (`POST
  # /recordings/:id/restore` la ramène avec ses cartes, d'un même rangement).
  def colonne_archivee_json(c, cartes)
    {
      id: c.id, name: c.recordable.display_name, color: c.recordable.color,
      archived_at: c.archived_at&.iso8601,
      cartes: cartes
    }
  end

  def carte_resume(r, sous_taches)
    c = r.recordable
    {
      id: r.id, title: r.title, due_on: c.due_on&.iso8601, on_hold: c.on_hold?,
      completed_at: c.completed_at&.iso8601,
      sous_taches: sous_taches[r.id],
      assignees: c.assignees.map { personne(_1) }
    }
  end

  def sous_taches_de(rec)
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

    permises = projet.assignable_users.pluck(:id).to_set
    projet.people_candidates.select { permises.include?(_1.id) }.map { personne(_1) }
  end
end
