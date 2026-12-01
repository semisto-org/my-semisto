# Le dépli des accomplies — PAR LISTE, et servi par le serveur.
#
# Relevé sur le vrai Basecamp le 2026-08-03 (VISUAL-SPEC §15) : leur « Hide
# completed » n'est pas un interrupteur d'écran. L'affordance visible est une
# LIGNE REPLIÉE en pied de chaque liste — « 2 completed » — qui se déplie sur
# place. Le lien qui apparaît au survol n'en est qu'un doublon. Le nôtre était
# un bouton global dans la barre d'actions : un seul état pour toutes les
# listes, ce qui rend le geste inutilisable dès qu'on en a cinq.
#
# L'état vit donc dans l'URL, en tableau d'identifiants (`completed[]=<id>`) :
# déplier la liste A n'engage pas la liste B, le dépli survit à un partage de
# lien, et rien n'exige JavaScript — la ligne est un simple `link_to`.
module TodosetsHelper
  # `params[:completed]` arrive normalement en tableau. Un `?completed=5` écrit
  # à la main donnerait une chaîne, et une clé indexée donnerait des
  # `Parameters` : on normalise en chaînes plutôt que de faire confiance à
  # l'URL, une valeur inattendue ne correspondant simplement à aucune liste.
  # 2026-10-09 — la tâche est-elle dans les « Tâches prioritaires » de la
  # personne ? Un seul aller-retour pour toute la page : le menu de chaque ligne
  # pose la question.
  def prioritaire?(todo)
    @prioritaires_ids ||= UpNextItem.where(user: Current.user).pluck(:recording_id).to_set
    @prioritaires_ids.include?(todo.id)
  end

  # T-i — « Cheryl W. » : le prénom et l'initiale, comme leur pastille
  # d'assigné (VISUAL-SPEC §18). Un nom d'un seul mot se rend tel quel.
  #
  # #1063 — se calcule sur `full_name` et NON sur `display_name`, qui rend
  # désormais le prénom seul. Ce n'est pas une des trois exceptions de #1063 :
  # cette pastille montrait déjà le prénom, et l'initiale est ce qui la
  # distingue d'une autre Nora. Branchée sur le prénom seul, la méthode perdrait
  # la moitié dont elle tire l'initiale et rendrait « Nora » — la parité
  # Basecamp « Cheryl W. » disparaîtrait sans que personne ne l'ait décidé.
  def prenom_initiale(user)
    mots = user.full_name.split
    mots.size < 2 ? user.display_name : "#{mots.first} #{mots.last[0]}."
  end

  # T-g — les destinations d'un déplacement : chaque projet accessible du hub
  # qui porte un todoset, ses listes actives, SANS la liste courante (mesuré
  # chez eux : le Move l'exclut — la copie, elle, l'offre). Calculé à
  # l'ouverture du geste seulement, jamais sur un rendu ordinaire.
  def move_destinations_for(todo)
    list_destinations(exclure: todo.parent_id)
  end

  # 2026-08-28 — les tâches qui peuvent ACCUEILLIR celle-ci en sous-tâche. Le
  # jumeau au menu du glisser : un geste réservé à la souris n'est pas un geste,
  # c'est une option pour la moitié des gens (au doigt, le drag HTML5 n'existe
  # pas). Bornées à la LISTE de la tâche — imbriquer par-dessus une liste
  # voisine serait un déplacement déguisé, et « Déplacer » existe pour ça.
  def nest_hosts_for(todo)
    return [] unless todo.parent
    todo.parent.children.where(recordable_type: "Todo").active
        .where.not(id: todo.id).order(:position, :created_at)
        .map { |t| [ t.title, t.id ] }
  end

  # T-h — la copie OFFRE la liste courante (mesuré : c'est Move qui l'exclut).
  def copy_destinations_for(_todo)
    list_destinations
  end

  # #649 — une destination est un CONTENEUR : une liste, ou l'un de ses
  # groupes. Sans les groupes au menu, une tâche déjà écrite ne pourrait jamais
  # entrer dans un groupe — seules les tâches à naître le pourraient, par la
  # ligne d'ajout du groupe. Le groupe se lit « Liste › Groupe » : sous le nom
  # du projet, deux entrées « Montée » de deux listes seraient indiscernables.
  def list_destinations(exclure: nil)
    Project.accessible_to(Current.user, Current.hub).order(:name).filter_map do |projet|
      set = projet.tools.find_by(kind: "todoset")&.root_recording
      next unless set
      # Fusion #647 (ordre position,created_at) + #649 (les groupes offerts en
      # destinations, « Liste › Groupe »).
      # ISC-598 — la todolist système des tâches libres n'est PAS offerte :
      # « déplacer hors de toute liste » n'est pas un geste Basecamp (chez eux
      # non plus, le picker n'offre que les listes).
      listes = set.children.where(recordable_type: "Todolist").without_loose_todolist.active.order(:position, :created_at)
      entrees = listes.flat_map { |l| [ [ l.title, l.id ] ] + l.todo_groups.map { |g| [ "#{l.title} › #{g.title}", g.id ] } }
      entrees = entrees.reject { |(_, id)| id == exclure } if exclure
      next if entrees.empty?
      [ projet.name, entrees ]
    end
  end

  # #647 — déplacer une LISTE : sa destination est un PROJET, pas une liste (elle
  # est enfant de racine d'outil — c'est `move_to_project!` de la spine). Tous les
  # projets accessibles du hub sauf le courant, à l'image du ··· partagé.
  #
  # Un projet SANS outil To-dos reste OFFERT : l'outil s'y installe à l'arrivée
  # (`landing_parent_in`, comportement spine depuis ISC-172). L'exclure rendrait
  # le geste plus étroit que la spine et ferait dépendre une destination d'un
  # détail d'installation que l'utilisateur ne voit pas.
  def list_move_project_destinations(list)
    Project.accessible_to(Current.user, Current.hub).where.not(id: list.bucket_id).order(:name)
  end

  # ISC-889 — déplacer L'OUTIL : mêmes destinations qu'une liste (tout projet
  # accessible du hub sauf le courant), et pour la même raison — un projet sans
  # To-dos reste offert, l'outil s'y installe à l'arrivée. Écrit à côté de son
  # jumeau plutôt que réutilisé tel quel : celui des listes prend une LISTE en
  # argument, et lui faire accepter deux types d'objet pour lire le même
  # `bucket_id` aurait coûté plus en ambiguïté qu'en lignes.
  def todoset_move_project_destinations(todoset)
    Project.accessible_to(Current.user, Current.hub).where.not(id: todoset.bucket_id).order(:name)
  end

  # #648 — copier une LISTE : sa destination est un TODOSET, et le projet
  # COURANT est OFFERT (précédent T-h, mesuré : c'est Move qui exclut la
  # destination locale). Un projet sans outil To-dos n'a pas de todoset à
  # offrir — il est écarté plutôt qu'installé au passage : une copie crée du
  # contenu, elle n'équipe pas un projet à l'insu de qui la demande.
  def list_copy_todoset_destinations
    Project.accessible_to(Current.user, Current.hub).order(:name).filter_map do |projet|
      set = projet.tools.find_by(kind: "todoset")&.root_recording
      [ projet.name, set.id ] if set
    end
  end

  def completed_unfolded_ids
    brut = params[:completed]
    (brut.is_a?(Array) ? brut : [ brut ]).compact_blank.map(&:to_s)
  end

  def completed_unfolded?(list)
    completed_unfolded_ids.include?(list.id.to_s)
  end

  # LE TIROIR DES SOUS-TÂCHES (2026-08-28) — même mécanique que le dépli des
  # accomplies, et pour la même raison : l'état vit dans l'URL, en tableau
  # d'identifiants (`sous_taches[]=<id>`). Ouvrir le tiroir d'une tâche n'engage
  # pas celui de la voisine, l'état survit à un partage de lien, et le lien
  # reste un lien — sans JavaScript, la page se recharge et le tiroir est là.
  def subtasks_unfolded_ids
    brut = params[:sous_taches]
    (brut.is_a?(Array) ? brut : [ brut ]).compact_blank.map(&:to_s)
  end

  # Le tiroir s'ouvre par l'URL… ou parce que le serveur vient d'y ranger
  # quelque chose : après une imbrication au glisser, la réponse rejoue la ligne
  # d'accueil et le tiroir DOIT s'ouvrir sur la sous-tâche qui arrive — c'est la
  # confirmation du geste, à l'endroit exact où on a lâché. Le paramètre d'URL
  # n'existe pas dans cette réponse : le contrôleur le dit par `@force_drawer`.
  def subtasks_unfolded?(todo)
    @force_drawer == todo.id || subtasks_unfolded_ids.include?(todo.id.to_s)
  end

  # L'ÉCRAN COURANT, avec son état de vue. Une ligne se rend sur deux écrans —
  # le todoset et la page de liste — et un chemin codé en dur sur le todoset
  # aurait fait sauter d'écran qui déplie un tiroir depuis la page de liste.
  def todo_screen_path(**extra)
    return todolist_path(@list, **extra) if @list
    todoset_screen_path(@todoset, q: @q, display: params[:display],
                        completed: completed_unfolded_ids.presence, **extra)
  end

  # 2026-10-28 — L'ÉCRAN D'UN OUTIL TÂCHES, là où il est rendu. Partout ailleurs
  # c'est `todoset_path` ; dans la lentille Academy › Tâches (`@taches_lentille`),
  # qui empile plusieurs outils sur une page, chaque geste du ··· (renommer,
  # déplacer, insérer…) se rouvre SUR CETTE PAGE, avec ses filtres — sinon la
  # coordination serait renvoyée dans le projet qu'elle voulait ne plus ouvrir.
  # Les états de vue (`edition_liste=…`) sont des ids : ils valent pour une page
  # qui porte plusieurs outils. Le pendant serveur des redirections est
  # `ApplicationController#todoset_return_path`.
  def todoset_screen_path(todoset, **opts)
    return todoset_path(todoset, **opts) unless @taches_lentille

    academio_tasks_path(**academio_tasks_state, **opts.except(:display).compact)
  end

  # Les filtres de la lentille (session, « les miennes »), qu'un geste garde.
  def academio_tasks_state
    { session_id: params[:session_id].presence, filtre: params[:filtre].presence }.compact
  end

  # L'état de vue complet, pour les liens ET les formulaires d'une ligne.
  def todo_view_state_params
    { q: @q, display: params[:display], completed: completed_unfolded_ids.presence,
      sous_taches: subtasks_unfolded_ids.presence }.compact
  end

  # La bascule d'UN tiroir, les autres conservés tels quels — `presence` écarte
  # le tableau vide, comme pour les accomplies.
  def toggle_subtasks_path(todo)
    ids = subtasks_unfolded?(todo) ? subtasks_unfolded_ids - [ todo.id.to_s ] : subtasks_unfolded_ids + [ todo.id.to_s ]
    todo_screen_path(sous_taches: ids.presence, anchor: "todo_line_#{todo.id}")
  end

  # La bascule d'UNE liste, les autres conservées telles quelles. `presence`
  # écarte le tableau vide : `{ completed: [] }.to_query` rendrait `completed[]=`
  # dans l'URL, une queue de paramètre pour dire « rien ».
  def toggle_completed_path(todoset, list, **extra)
    ids = completed_unfolded?(list) ? completed_unfolded_ids - [ list.id.to_s ] : completed_unfolded_ids + [ list.id.to_s ]
    todoset_screen_path(todoset, **extra, completed: ids.presence)
  end
end
