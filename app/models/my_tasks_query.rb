# Le travail qui m'est assigné et qui reste ouvert, dans un hub.
#
# Extrait du contrôleur parce qu'un second lecteur est arrivé : l'email
# hebdomadaire (« Emailing tasks every Monday »). Réécrit là-bas, il aurait
# dérivé de l'écran au premier changement — et un email qui ne dit pas la même
# chose que l'écran est pire que pas d'email.
#
# Les deux règles que le contrôleur portait et qu'il fallait garder :
#   • `.active` — une tâche archivée ou à la corbeille n'est plus du travail ;
#   • une carte se termine en entrant dans la colonne « Terminé » (ISC-122),
#     pas par une case cochée : d'où `done?` là où la to-do a `completed?`.
class MyTasksQuery
  def initialize(user, hub)
    @user = user
    @hub = hub
  end

  # #784 — « Show my completed tasks… » de la popup. La définition de « ma tâche
  # TERMINÉE » vit ici et pas dans le contrôleur, pour exactement la raison qui a
  # fait naître `open_recordings` : deux lecteurs finiraient par diverger, et une
  # to-do se termine par une case cochée quand une carte se termine en entrant
  # dans la colonne « Terminé » (ISC-122). Une seule règle, deux formes.
  COMPLETED_LIMIT = 50

  def open_recordings = todos + cards

  # Une SEULE définition de « terminé », deux formes : la to-do a une case
  # cochée, la carte se termine en entrant dans la colonne « Terminé »
  # (ISC-122). Les quatre listes de cette classe la lisent ici, et « Tâches
  # prioritaires » (`UpNextItem.recordings_for`) aussi. `try` : on peut mettre
  # en priorité autre chose qu'une tâche, qui ne se termine jamais.
  def self.finished?(recording)
    recording.recordable_type == "Card" ? recording.recordable.done? : recording.recordable.try(:completed?).present?
  end

  # Les 50 dernières terminées, la plus récente en tête. `completed_at` peut être
  # nul sur une donnée ancienne : elle passe en fin de liste plutôt que de faire
  # tomber le tri.
  def completed_recordings
    (completed_todos + done_cards)
      .sort_by { |r| r.recordable.completed_at || Time.at(0) }
      .reverse
      .first(COMPLETED_LIMIT)
  end

  # ── « Ce que j'ai confié » — l'AUTRE axe du même écran ────────────────────────
  #
  # Non plus ce qui m'est assigné, mais ce que J'AI assigné à quelqu'un d'autre.
  # La règle arrive ici (#1032) exactement pour ce qui a fait naître
  # `completed_recordings` : cet onglet a maintenant DEUX lecteurs de « terminé »
  # — la liste de ce qui reste, et le dépliant de ce qui est fait. Recopier la
  # définition dans une méthode privée du contrôleur, c'est la voir diverger au
  # premier changement, et un écran qui ne dit pas la même chose que son
  # dépliant est pire que pas de dépliant.
  #
  # Rend des COUPLES [personne à qui j'ai confié, recording] : le groupe de
  # l'écran vient de la LIGNE D'ASSIGNATION, pas de `assignees.first` — une tâche
  # peut avoir été confiée à Untel par moi puis à Unetelle par quelqu'un d'autre,
  # et c'est la personne à qui JE l'ai confiée qui appartient à cet écran.
  def delegated_pairs = delegated(completed: false)

  # Les 50 dernières confiées ET achevées, la plus récente en tête — même borne
  # et même tri que `completed_recordings` : les deux onglets répondent pareil.
  def completed_delegated_pairs
    delegated(completed: true)
      .sort_by { |_, r| r.recordable.completed_at || Time.at(0) }
      .reverse
      .first(COMPLETED_LIMIT)
  end

  private

  attr_reader :user, :hub

  def visible = Recording.visible_to(user, hub)

  def finished?(recording) = self.class.finished?(recording)

  def todos = assigned_todos.reject { |r| finished?(r) }

  def completed_todos = assigned_todos.select { |r| finished?(r) }

  def cards = assigned_cards.reject { |r| finished?(r) }

  def done_cards = assigned_cards.select { |r| finished?(r) }

  # #784 — `parent` préchargé : la popup groupe par PROJET puis par LISTE.
  #
  # ISC-882 — et le parent DU parent avec lui, sur DEUX crans. La liste d'une
  # tâche groupée est deux crans au-dessus (Todolist > TodoGroup > Todo) et le
  # tableau d'une carte aussi (CardTable > CardColumn > Card) : sans ce second
  # niveau, remonter le lieu d'une ligne coûte une requête PAR LIGNE — ce que
  # `ancestor_todolist` fait déjà silencieusement sur les tâches groupées.
  # Deux crans suffisent : la chaîne des to-dos n'a pas d'étage de plus.
  PARENTS = { parent: [ :recordable, { parent: :recordable } ] }.freeze

  def assigned_todos
    ids = TodoAssignment.where(user: user).pluck(:todo_id)
    lot("Todo", ids)
  end

  def assigned_cards
    ids = CardAssignment.where(user: user).pluck(:card_id)
    lot("Card", ids)
  end

  # Le lot de recordings d'un type — avec L'AIGUILLE DE RETOUR reposée à la main.
  #
  # `Card#done?` demande sa colonne à `recording.parent.recordable` — la règle
  # ISC-122, à sa place, sur le modèle. Mais `recording` est un `has_one`
  # POLYMORPHE : Rails ne sait pas qu'il vient précisément du recording qu'on
  # tient déjà, et le redemande à la base. Trois requêtes PAR CARTE (le
  # recording, son parent, la colonne) pour une question à laquelle les objets
  # déjà chargés répondaient — mesuré le 2026-09-02 sur cet écran.
  #
  # On repose donc le lien inverse sur ce que le préchargement vient de rendre.
  # Ce n'est PAS une seconde définition de « terminé » : la règle reste chez
  # `Card`, on lui évite l'aller-retour. Le test de requêtes d'`AssignedByMeTest`
  # rougit si quelqu'un retire cette ligne.
  def lot(type, ids)
    visible.active
           .where(recordable_type: type, recordable_id: ids)
           .preload(:recordable, :bucket, **PARENTS)
           .each { |r| r.recordable.association(:recording).target = r }
  end

  def delegated(completed:)
    delegated_for("Todo", TodoAssignment, :todo_id, completed) +
      delegated_for("Card", CardAssignment, :card_id, completed)
  end

  # Bornées par `visible_to` comme tout le reste de l'écran : quitter un projet
  # fait disparaître ce qu'on y avait confié — y compris de la liste des
  # terminées — sinon l'écran garderait des titres qu'on n'a plus le droit de lire.
  def delegated_for(type, jointure, cle, completed)
    par_cible = jointure.confiees_par(user).preload(:user).group_by { |l| l.public_send(cle) }
    return [] if par_cible.empty?

    lot(type, par_cible.keys)
      .select { |r| finished?(r) == completed }
      .flat_map { |r| par_cible.fetch(r.recordable_id, []).map { |ligne| [ ligne.user, r ] } }
  end
end
