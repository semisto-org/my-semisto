module MyTasksHelper
  # Une page v1 de « Mes tâches » lue en `?ancienne=1` le reste d'un lien à l'autre (onglets, dépliant des terminées,
  # « Déplacer ») : sans cela le premier clic partirait vers l'écran React. Vide pour la page servie normalement
  # (prise d'identité) et pour la popup, dont les liens visent ses propres cadres.
  def ancienne_de_la_page
    params[:ancienne].present? ? { ancienne: 1 } : {}
  end

  # ISC-882 — OÙ vit la tâche, en un mot.
  #
  # Michael, 2026-09-02 : « Il serait utile de voir le nom de la liste de tâches,
  # si la tâche est dans une liste. » Le projet seul ne dit pas où aller la
  # chercher : « Cursus 2026-2027 » a quatre listes.
  #
  # LA CARTE PORTE SON TABLEAU, pas sa colonne — arbitrage de #1032, celui de
  # l'ISA. Ce champ répond à « où est-ce », et le pendant d'une liste de tâches
  # est le tableau : la colonne, elle, est un ÉTAT qui bouge (Triage → En cours →
  # Terminé), et l'état a maintenant sa réponse propre avec le dépliant des
  # terminées. « Projet · Tableau » forme une adresse ; « Projet · En cours » n'en
  # est pas une.
  #
  # AUCUNE REQUÊTE : `MyTasksQuery::PARENTS` précharge deux crans de parents, et
  # deux crans suffisent aux deux chaînes — Todolist > TodoGroup? > Todo, et
  # CardTable > CardColumn > Card, dont `root_recording` est justement le
  # tableau. Un test compte les requêtes.
  #
  # Rend `nil` quand la tâche ne vit dans aucune liste : la vue n'affiche alors
  # rien, plutôt qu'un libellé creux ou un séparateur orphelin.
  def assigned_task_place(recording)
    if recording.recordable_type == "Card"
      recording.root_recording.title.presence
    else
      recording.ancestor_todolist&.title.presence
    end
  end

  # 2026-10-30 (Michael) — OÙ MÈNE le titre d'un sous-groupe : la liste de
  # tâches de la to-do, le tableau de la carte. Le sous-groupe est formé par
  # endroit (`MyTasksController#grouper`), sa première ligne suffit donc à le dire.
  # `nil` pour une to-do hors liste (« Sans liste ») : le titre reste du texte.
  # Les parents sont préchargés (voir `assigned_task_place`) : aucune requête.
  def my_tasks_sublist_path(recording)
    if recording.recordable_type == "Card"
      card_table_path(recording.root_recording) if recording.root_recording
    elsif (liste = recording.ancestor_todolist)
      todolist_path(liste)
    end
  end

  # 2026-11-27 (Michael) — OÙ MÈNE le titre d'une tâche de « Mes tâches ». Il
  # menait au projet, ce qui revenait à « nulle part » : il fallait y retrouver
  # la tâche. Il ouvre désormais la LISTE où elle vit (l'outil Tâches pour une
  # tâche libre), avec SA ligne déjà
  # remplacée par le formulaire d'édition rapide (`?edition=<id>`, le même que
  # « Modifier » du menu ··· de la ligne), l'ancre faisant défiler jusqu'à elle.
  #
  # Depuis l'écran React des tâches : si la tâche en a un (`LienV2`), le titre mène à sa page React. Les
  # `?edition=` ci-dessous ne servent plus qu'aux tâches SANS écran React.
  #
  # Repli sur la page de la tâche quand la liste n'a pas de ligne à éditer :
  # une sous-tâche (son parent est une tâche, elle vit dans un tiroir) ou une
  # tâche terminée (rangée sous le pli des accomplies). Une carte ouvre sa fiche.
  # Les parents sont préchargés (voir `assigned_task_place`) : aucune requête.
  def my_task_open_path(recording, termine: false)
    return card_path(recording) if recording.recordable_type == "Card"

    # L'écran React existe : la page de la tâche, où elle se modifie (la page de liste React n'ouvre
    # plus d'édition rapide ni ne défile jusqu'à la ligne).
    react = LienV2.app_url_path(recording)
    return react if react

    parent = recording.parent
    liste = recording.ancestor_todolist
    unless !termine && liste && parent && Recording::TODO_CONTAINER_TYPES.include?(parent.recordable_type)
      return todo_path(recording)
    end

    edition = { edition: recording.id, anchor: "edition-#{recording.id}" }
    # Les « Tâches libres » vivent dans une liste système cachée : leur écran
    # est celui de l'outil Tâches, pas une page de liste.
    if liste.recordable.loose? && liste.parent
      todoset_path(liste.parent, **edition)
    else
      # Sans écran React (second outil Tâches, outil éteint) la page de liste v1 est servie ; `ancienne: 1`
      # la garde servie même si la liste redirigeait un jour.
      todolist_path(liste, **edition, ancienne: 1)
    end
  end

  # 2026-10-28 — les destinations du geste « Déplacer », calculées UNE fois par
  # rendu (une seule ligne est ouverte à la fois, mais la vue peut demander).
  def task_move_destinations(exclude: nil)
    @task_move ||= TaskMove.new(user: Current.user, hub: current_hub)
    @task_move.destinations(exclude: exclude)
  end
end
