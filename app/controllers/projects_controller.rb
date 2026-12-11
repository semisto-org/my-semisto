class ProjectsController < ApplicationController
  before_action :require_hub
  # `set_project` porte le contrôle d'accès projet (ISC-443). Il n'était posé que
  # sur `:show` — et `trash` / `archived` refaisaient leur propre `find`, sans
  # contrôle : un membre du hub non membre d'un projet `invite_only` y lisait les
  # titres de tout ce qui a été mis à la corbeille ou archivé. Une règle d'accès
  # ne tient que si elle est posée sur TOUTES les portes du contrôleur.
  # 1176 §6.2 — `edit` et `update` REJOIGNENT la liste. `edit` est une porte neuve
  # (l'écran « Nom et description ») ; `update` refaisait son propre `find` sans
  # contrôle, si bien qu'un membre du hub non membre d'un projet `invite_only`
  # pouvait le renommer par un PATCH direct. La règle vaut pour les portes
  # d'ÉCRITURE avant tout.
  # #1170 (ISC-1071) — `show` SEUL change de porte : il s'ouvre désormais à tout
  # membre du hub, en LECTURE. Les autres — `edit`, `update`, `move_to_trash`,
  # `save_as_template`, et même `trash`/`archived` (qui listent ce que le projet
  # a jeté ou rangé, deux vues de travail) — gardent la porte de l'appartenance.
  before_action :set_project, only: %i[trash archived edit update move_to_trash save_as_template remove_icon]
  before_action :set_openable_project, only: %i[show]
  # C0 (v2 access model): the settings belong to the project's admins, and so do
  # the template copy and the image (`remove_icon` had no access check at all).
  before_action :require_manageable_project, only: %i[edit update save_as_template remove_icon]

  def index
    # L'accueil des projets est l'écran React (`/app/projets` : QG, « À lire », projets mis en avant, dossiers,
    # favoris, récemment visités, personnes actives, modèles, archivés). Reste servie la page v1 en prise d'identité
    # (l'écran React ne s'ouvre pas au nom de quelqu'un d'autre, #285) et sur `?ancienne=1`, que mesurent les sondes
    # des lentilles (barre permanente, cadre, gabarits de page) et les bancs qui ont besoin d'une page v1 connectée.
    return if params[:ancienne].blank? && !impersonating? && redirige_vers_react

    # ISC-878 (#1031) — `with_rich_text_description` est parti : la carte de
    # projet ne rend plus le descriptif, et plus rien sur cet écran ne le lit.
    # Un préchargement qui ne sert plus est une requête payée pour rien.
    # #1262 (ISC-1325) — `tools: :root_recording` et non plus `:tools` seul : la
    # carte projet porte un point « nouveau » sur son icône Chat, et traduire un
    # outil en salon (`root_recording.recordable_id`) sans ce préchargement
    # coûterait une requête par outil de chaque carte. Le compte, lui, tient en
    # UNE requête pour toute la page (voir `@chat_unread` plus bas).
    #
    # Vitesse (2026-10-19) — la visibilité se lit en SQL (`accessible_to`, la
    # règle de `visible?` écrite une fois) et les cartes seules reçoivent leurs
    # membres et leurs outils (plus bas, `precharger_les_cartes`). `@projects`
    # ne sert qu'à compter, filtrer et trier : précharger membres et outils de
    # TOUS les projets du hub pour en montrer une quinzaine coûtait plus d'un
    # tiers du temps de la page sur un hub d'une centaine de projets.
    @projects = Project.accessible_to(Current.user, current_hub).active.where(is_template: false)
                       .with_attached_icon # ISC-596 — la carte teste l'attachement : préchargé
                       .includes(:pole, :folder).order(:name).to_a
    @templates = current_hub.projects.active.where(is_template: true).order(:name)
    # ISC-909 (#1031, relevé Michael 2026-09-02) — UN DOSSIER DONT ON NE VOIT
    # AUCUN PROJET NE S'AFFICHE PAS. La liste rendait `folders.ordered` sans
    # regarder ce que la personne peut ouvrir : un dossier dont tous les projets
    # sont sur invitation sans elle s'affichait quand même, avec « 0 projet ».
    # Le compteur, lui, suivait déjà la bonne règle — il compte sur `@projects`,
    # déjà filtré par visibilité. La règle de visibilité n'est donc PAS
    # recopiée : elle est LUE là où elle a déjà été appliquée.
    #
    # UN DOSSIER RÉELLEMENT VIDE, LUI, RESTE VISIBLE — et ce n'est pas un oubli.
    # Le critère de l'issue proposait de le cacher aussi, en demandant qu'on le
    # confirme. Mesuré : ça casse #824. Sur l'accueil, une carte de dossier est
    # aussi une CIBLE DE DÉPÔT — on crée un dossier depuis cette page puis on y
    # glisse un projet. Caché tant qu'il est vide, « Nouveau dossier » produit
    # un dossier qu'on ne revoit jamais et qu'on ne peut plus remplir au geste
    # prévu pour ça (`folders_drag_test` rougit là-dessus, banc à l'appui).
    #
    # Les mots de Michael portent sur l'ACCÈS — « si l'utilisateur n'a accès à
    # aucun projet dans un dossier » — et un dossier vide ne cache l'accès de
    # personne : il attend son contenu. La règle est donc « le dossier a des
    # projets, et aucun ne t'est visible ». Un mot à changer si Michael veut la
    # version stricte.
    dossiers_habites = @projects.filter_map(&:folder_id).to_set
    peuplés = current_hub.projects.active.where(is_template: false)
                         .where.not(folder_id: nil).distinct.pluck(:folder_id).to_set
    @folders = current_hub.folders.ordered.reject { |f| # #824 — l'ordre posé à la main
      peuplés.include?(f.id) && !dossiers_habites.include?(f.id)
    }

    # Tableau de bord (design « Projet et homepage »).
    #
    # ISC-883 (#1031, décision Michael 2026-09-02) — LE FIL DU COMPTE A QUITTÉ
    # L'ACCUEIL, sa requête comprise. On y accède par le lien « Activité » de
    # l'en-tête, et c'est jugé suffisant. Arbitrage ASSUMÉ, pas la correction
    # d'un doublon : Michael pensait que ce bloc répétait « Mon activité » de la
    # barre ; vérification faite, non — la barre ne montre que SES propres
    # actions (#742), cette colonne montrait tout le hub visible. Il a maintenu
    # sa décision en le sachant.
    visible_ids = @projects.map(&:id)
    since = 24.hours.ago
    active_ids = Event.where(bucket_id: visible_ids).where("created_at > ?", since)
                      .distinct.pluck(:actor_id)
    @active_people = User.where(id: active_ids).limit(12).to_a
    @active_count = active_ids.size

    # 1159 — favoris (épingles perso) en tête du Home.
    @starred_ids = ProjectMembership.where(user: Current.user, project_id: visible_ids, starred: true)
                                    .pluck(:project_id).to_set

    # Le QG SORT DU REGISTRE (relevé Michael 2026-09-09) — « il devrait être
    # séparé de tous les autres projets, même s'il est marqué comme favori ».
    # Un projet que tout le hub partage et qu'on ne peut ni archiver ni
    # supprimer n'est pas une carte parmi trente : rangé dans la grille des
    # favoris ou des récents, il se noyait. Il prend donc son propre bandeau,
    # juste sous la barre d'action, et QUITTE les deux listes — y compris
    # quand la personne l'a étoilé : l'étoile ne peut plus le déplacer, elle
    # n'a plus d'endroit où le mettre. `@projects` reste ENTIER : c'est lui qui
    # compte les projets d'un dossier et qui borne les personnes actives.
    @hq = @projects.find(&:hq?)
    # Les projets MIS EN AVANT (Michael, 2026-09-30 : un par pôle — Academy,
    # Design Lab, Pépinière-école, Food Forest Heroes) ont leur rangée entre le
    # QG et les dossiers, et quittent favoris et récents pour la même raison que
    # le QG : une carte déjà montrée en haut n'a pas à revenir plus bas. Ceux que
    # la personne ne voit pas ne sont pas là — `@projects` est déjà filtré.
    @featured = @projects.select { |p| p.featured? && !p.hq? }
    @listables = @projects - [ @hq, *@featured ].compact

    @favorites = @listables.select { |p| @starred_ids.include?(p.id) }

    # 1159 / H4 — « jusqu'à 10 récemment visités, non étoilés ». Deux étages :
    # tout visité passe avant tout jamais-visité (un COALESCE naïf ferait
    # doubler les visités d'hier par un projet créé à l'instant) ; les
    # jamais-visités se replient sur la fraîcheur de création. Le reste vit à
    # un geste : ⌘J, La totale.
    visits = ProjectVisit.where(user: Current.user, project_id: visible_ids)
                         .pluck(:project_id, :visited_at).to_h
    @recents = @listables.reject { |p| @starred_ids.include?(p.id) }
                        .sort_by { |p| [ visits.key?(p.id) ? 0 : 1, -(visits[p.id] || p.created_at).to_f ] }
                        .first(10)

    # #1262 (ISC-1325) — les lignes de salon non lues de TOUS les projets de
    # l'accueil, en UNE requête (`{ tool_id => n }`). La carte et le bandeau du
    # QG lisent cette table ; aucun des deux ne compte pour son compte.
    cartes = precharger_les_cartes([ @hq, *@featured, *@favorites, *@recents ].compact.uniq)
    @chat_unread = Campfire.unread_counts_by_tool_for(Current.user, cartes.flat_map(&:tools))

    # La porte discrète vers les projets rangés — comptés selon la MÊME règle
    # de visibilité que la page (un compte qui promet plus qu'on ne verra ment).
    @archived_count = Project.accessible_to(Current.user, current_hub)
                             .where(status: "archived", is_template: false).count
  end

  # ── ISC-1075 (#1170) — L'ANNUAIRE DES PROJETS ────────────────────────────────
  #
  # « Chaque utilisateur a besoin d'un endroit sur Terranova où c'est un peu le
  # sitemap : il doit pouvoir voir tous les projets qui existent, bien classés,
  # bien organisés, éventuellement par dossier, mais avec la liste vraiment de
  # tout » (Michael, 2026-09-09) — et « un annuaire agréable à parcourir est
  # idéal ».
  #
  # C'EST UN ÉCRAN À PART, ET C'EST TOUT LE POINT. La page d'accueil ne bouge pas
  # d'un iota (ISC-1074, demande explicite : « sur la homepage, l'utilisateur ne
  # doit pas être perdu avec les autres projets ») ; la découverte a sa propre
  # destination, qu'on ouvre quand on la cherche.
  #
  # La porte est `readable_in_hub` — jamais `accessible_to` élargi. La corbeille
  # (#807) et les gabarits n'y sont pas, le scope les exclut lui-même.
  def directory
    # L'annuaire est la vue « Tous les projets » de l'écran React (groupes par dossier puis par type) ;
    # « Mes projets » (`scope=mine`) en est la vue par défaut.
    return if redirige_vers_react

    base = Project.readable_in_hub(Current.user, current_hub)
                  .with_rich_text_description
                  .with_attached_icon
                  .includes(:pole, :folder, :members)
    @member_ids = ProjectMembership.where(user: Current.user).pluck(:project_id).to_set
    # La bascule « Mes projets / Tous ». Côté serveur et non côté client : le
    # champ de filtre, lui, est client (il réduit ce qui est rendu) ; la bascule,
    # elle, change ce qu'on va chercher, et l'état doit rester partageable.
    @scope = params[:scope].to_s == "mine" ? "mine" : "all"
    projets = base.to_a
    projets.select! { |p| @member_ids.include?(p.id) } if @scope == "mine"

    # La dernière activité, en UNE requête agrégée plutôt qu'une par carte.
    # Repli sur `updated_at` : un projet neuf n'a pas encore d'événement, et une
    # carte sans date se lit comme une carte morte.
    @last_activity = Event.where(bucket_id: projets.map(&:id)).group(:bucket_id).maximum(:created_at)
    tri = lambda do |p|
      [ @member_ids.include?(p.id) ? 0 : 1, -(@last_activity[p.id] || p.updated_at).to_f, p.name.to_s.downcase ]
    end

    actifs, archives = projets.partition { |p| p.status == "active" }
    @groups = grouper_pour_annuaire(actifs.sort_by(&tri))
    @archived = archives.sort_by(&tri)
    @total = projets.size
  end

  # 1159 — bascule le favori du projet courant pour l'utilisateur (épingle perso).
  def star
    project = current_hub.projects.find(params[:id])
    return head :not_found unless visible?(project)

    ProjectMembership.etoiler!(project: project, user: Current.user)
    # H6 (1159) — revenir là d'où l'on vient : la carte d'accueil retombe sur
    # l'accueil, l'étoile de l'en-tête ramène au projet.
    redirect_back(fallback_location: root_path)
  end

  # PATCH /projects/:id/filing — #824. Ranger (ou déranger) un projet d'un
  # dossier d'un seul geste : la carte se glisse sur la carte du dossier depuis
  # l'accueil, et le `select` du menu réglages reste le chemin sans souris.
  #
  # Le dossier est cherché DANS `current_hub` : un id forgé pointant sur le
  # dossier d'un autre hub lève `RecordNotFound` plutôt que de ranger le projet
  # hors de son tenant. Un `folder_id` vide sort le projet de son dossier.
  def filing
    project = current_hub.projects.find(params[:id])
    return head :not_found unless visible?(project)

    folder_id = params[:folder_id].presence
    folder = folder_id ? current_hub.folders.find(folder_id) : nil
    project.update!(folder: folder)
    # On revient là d'où l'on vient — l'accueil, ou la page du dossier qu'on
    # vient de quitter. Le geste ne déplace pas la personne.
    redirect_back(fallback_location: root_path)
  end

  def from_template
    template = current_hub.projects.find(params[:template_id])
    project = Project.create_from_template(template, hub: current_hub,
                                           name: params[:name].presence || "#{template.name} (copie)", creator: Current.user)
    redirect_to project, notice: t("flash.projects.created_from_template", template: template.name)
  end

  # 1176 — le picker de création. La liste canonique vit sur le modèle (`Project`),
  # pour que le web et l'API (#344) installent exactement le même outillage.
  # #1025 — et elle se lit PAR HUB : `Project.pickable_tools(current_hub)`, appelé
  # aux trois endroits qui en ont besoin. L'alias `PICKABLE_TOOLS` qui vivait ici
  # est parti avec : une constante ne peut pas connaître le hub de la requête, et
  # la garder aurait laissé une seconde liste, fausse dès la première bascule.

  # D'où vient la création, et donc où l'on retourne. Un designer qui clique
  # « Nouveau jardin-forêt » DANS Conceptio atterrissait sur la page Projecto du
  # projet, au milieu du Tableau de messages et du Tableau de cartes, sans que
  # rien ne le ramène à l'outil qu'il venait de quitter — il devait retrouver la
  # tuile Conceptio pour commencer à dessiner. La provenance voyage donc avec le
  # formulaire, et seulement quand elle est déclarée : une création lancée depuis
  # Projecto garde exactement son comportement.
  RETURN_LENSES = { "conceptio" => ->(project) { project.design? },
                    "academio"  => ->(project) { project.academy? } }.freeze

  def new
    # « Nouveau projet » vit dans l'app React (`/app/projets/nouveau`), qui lit le type (`kind`) et le
    # hub dans l'adresse. Reste servie ici la création lancée DEPUIS UNE LENTILLE (`return_to`, et
    # `training_type_id` pour une session d'Academy) : le type y est figé et la création ramène à la
    # lentille (`RETURN_LENSES`, `after_create_path`), deux gestes que l'écran React n'a pas. Plus aucun
    # lien de l'app ne les construit (Academy a sa propre « Nouvelle activité » React) ; l'adresse écrite
    # à la main fonctionne encore.
    return if params[:return_to].blank? && params[:training_type_id].blank? && redirige_vers_react(hub: current_hub.id)

    # Le type peut ARRIVER PAR L'URL. Sans ça, une lentille qui veut offrir
    # « nouveau … » à son propre type n'a aucun chemin : Conceptio listait les
    # jardins-forêts du hub sans le moindre geste pour en commencer un, et le
    # designer devait savoir qu'on passe par Projecto et y choisir « Design » dans
    # un select. La liste des types reste la garde — un `kind` inconnu retombe sur
    # le défaut plutôt que d'ouvrir un formulaire qui échouera.
    kind = Project::KINDS.include?(params[:kind]) ? params[:kind] : "circle"
    # Une formation ne se crée que depuis Academy : hors de sa lentille, le type
    # retombe sur le défaut (il n'est plus au select).
    kind = "circle" if kind == "academy" && params[:return_to] != "academio"
    @project = current_hub.projects.new(kind: kind)
    # Venu d'une lentille, le type est DÉJÀ décidé : « Nouvelle activité » dans
    # Academy fait toujours une formation (Michael, 2026-10-05). Le select ne
    # s'affiche donc pas, le type voyage en champ caché. Seul un type que la
    # lentille sait ramener fige le formulaire (même garde que `after_create_path`).
    @kind_locked = RETURN_LENSES[params[:return_to]]&.call(@project) || false
    # Refonte, étape 6 — « Organiser une session » depuis la page d'une activité
    # du catalogue : la session naît déjà rattachée à son activité (et en reçoit
    # le gabarit à la création). Seule une activité du hub courant est acceptée.
    @project.training_type = current_hub.training_types.find_by(id: params[:training_type_id]) if @project.academy?
    @pickable_tools = Project.pickable_tools(current_hub)
  end

  def create
    @project = current_hub.projects.new(project_params.merge(creator: Current.user))
    if @project.save
      @project.project_memberships.find_or_create_by!(user: Current.user)
      install_picked_tools(@project)
      # ISC-837/839 — une FORMATION naît avec son outil « Formation ». Il ne peut
      # pas se choisir au picker (`Tool::UNINSTALLABLE_KINDS`) : sans cette ligne,
      # une activité créée à l'écran n'aurait aucune porte vers ses inscriptions,
      # ses séances et ses réglages — la tuile n'existerait tout simplement pas.
      @project.participant_list_root(creator: Current.user) if @project.academy?
      # Une session organisée depuis son activité en reçoit le gabarit (checklist,
      # catégories et packs, formateurs) — le geste « Appliquer le gabarit », fait
      # pour elle.
      @project.apply_template!(creator: Current.user) if @project.academy? && @project.training_type
      # Et un DESIGN naît avec son outil « Conception », pour la même raison.
      @project.conception_root(creator: Current.user) if @project.design?
      redirect_to after_create_path(@project), notice: t("flash.projects.created")
    else
      @pickable_tools = Project.pickable_tools(current_hub)
      @kind_locked = RETURN_LENSES[params[:return_to]]&.call(@project) || false
      render :new, status: :unprocessable_content
    end
  end

  # 1176 §6.2 — l'écran « Nom et description ». Le projet et son contrôle d'accès
  # viennent de `set_project`, comme pour toutes les autres portes.
  def edit
    # Les réglages d'un projet ordinaire sont l'écran React (`/app/projets/:id/reglages`), sauf un gabarit, une
    # session Academy, la prise d'identité et `?ancienne=1`. Une description que l'éditeur de l'app ne sait pas
    # garder (vidéo, cadre intégré) reste à la page v1 : l'écran React la montre en lecture seule et ne la réécrit
    # pas, la v1 est alors la seule à l'éditer (même règle que le gabarit d'un type, #313). La garde d'accès
    # (`set_project`, `require_manageable_project`) a déjà tranché.
    projet_a_son_accueil_react? && !@project.builder? && EditeurRiche.relisible_avec_pieces?(@project.description) && redirige_vers_react(id: @project.id)
  end

  def show
    # ISC-1131 — le projet du Terranova Builder N'A PAS de page de projet : son
    # écran, c'est la lentille. Un dock vide et une liste de membres où personne
    # ne figure ne diraient rien de ce qui s'y passe.
    return redirect_to builder_root_path if @project.builder?

    # La page d'un projet ordinaire est l'accueil React. Jamais pour un gabarit ni une session
    # Academy (leurs écrans ne sont pas ceux-là), jamais en prise d'identité, et `?ancienne=1`
    # garde la page v1 servie (la porte /ouvrir y mène pour les éléments sans écran React, ce qui
    # évite la boucle). La garde (`set_openable_project`) a déjà tranché : un autre hub est un 404.
    return if projet_a_son_accueil_react? && redirige_vers_react(id: @project.id)

    # H4 (1159) — la trace « j'étais là » qui nourrit « Récemment visités ».
    # Un upsert idempotent, et JAMAIS une adhésion (contrôle d'accès).
    # #1170 — pas de trace pour un LECTEUR : « Récemment visités » est une liste
    # de MES projets, et y faire entrer un projet dont je ne suis pas membre
    # remettrait par la fenêtre ce qu'ISC-1074 ferme à la porte.
    ProjectVisit.touch_visit(user: Current.user, project: @project) unless @read_only
    # 2026-10-28 — les outils sont des ONGLETS (`projects/_header`), qui les
    # lisent eux-mêmes. Reste ici la relecture d'une carte du Designer : son
    # onglet porte le nom lu sur le Designer, relu en arrière-plan s'il date.
    @project.tab_tools(current_hub).where(kind: "designer_map")
            .select(&:designer_card_stale?).each(&:refresh_designer_card_later)
    @chat_offert = Tool.hub_offers?("campfire", current_hub)
    @salons = @chat_offert ? @project.salons : []
    @chat_unread = Campfire.unread_counts_by_tool_for(Current.user, @salons.select(&:enabled))
    @members = @project.members.par_nom
    @non_members = current_hub.users.where.not(id: @project.member_ids).par_nom
  end

  # La corbeille et les éléments archivés d'un projet vivent dans l'app React
  # (`/app/projets/:id/corbeille`, `/app/projets/:id/elements-archives`). La garde
  # de `set_project` reste devant : un projet fermé ou d'un autre hub répond 404,
  # jamais une redirection qui confirmerait qu'il existe.
  def trash
    redirect_to "/app/projets/#{@project.id}/corbeille"
  end

  # 1133 — vue des enregistrements archivés du projet (parité Basecamp).
  def archived
    redirect_to "/app/projets/#{@project.id}/elements-archives"
  end

  def update
    project = @project
    # #809 — `:is_template` a quitté cette liste avec la bascule qui l'utilisait.
    # Un projet ne se TRANSFORME plus en modèle : il se COPIE (`save_as_template`).
    # Laisser le paramètre ouvert sans écran pour l'atteindre, c'est garder un
    # chemin par lequel un projet peut encore quitter la grille d'accueil en
    # silence. L'Adminland, elle, pose le drapeau au modèle (`Project#update!`),
    # sans passer par ce contrôleur.
    permitted = params.require(:project).permit(:name, :description, :color, :folder_id, :status, :access, :pole_id, :time_tracking_enabled, :icon,
                                                :starts_on, :ends_on, :featured, :nova_watch)
    # #112 — the time-tracking toggle is reserved to hub admins. So is
    # « mis en avant » : il réordonne l'accueil de tout le hub.
    permitted.delete(:time_tracking_enabled) unless current_membership&.admin?
    permitted.delete(:featured) unless current_membership&.admin?
    # #806 — un champ date VIDÉ doit effacer la date, pas être ignoré : sans ça,
    # « je me suis trompé de fin de projet » n'a aucune sortie, et le jalon
    # « Fin du projet » reste planté dans le calendrier pour toujours. Un `""`
    # arrivé du formulaire devient donc `nil`, et non la date d'aujourd'hui.
    %i[starts_on ends_on].each { |cle| permitted[cle] = nil if permitted.key?(cle) && permitted[cle].blank? }
    ancien_nom = project.name
    archive_demande = permitted[:status] == "archived" && !project.archived?
    # #807 — la mise à la corbeille NE PASSE PAS par cette porte. `update`
    # acceptait `status` en vrac : n'importe quel membre du projet pouvait le
    # faire disparaître par un PATCH forgé, sans confirmation, sans être admin,
    # et sans qu'aucun écran ne permette de le récupérer. La transition a
    # désormais sa propre action, réservée et confirmée.
    permitted.delete(:status) if permitted[:status] == "trashed"
    # Un refus de validation se DIT (bug « Flaya » : update! → 500 que Turbo
    # avale — l'archivage échouait sans un mot). L'erreur revient en alerte,
    # là d'où l'on vient.
    # 2026-10-28 — « Réglages du projet » porte aussi les onglets (ordre,
    # affichage, nom) et le retrait de l'image : un seul « Enregistrer ».
    # Les onglets arrivent indexés par id (`tabs[ID][name|enabled|position]`) :
    # une case à cocher et son champ caché partagent un nom, ce qu'un tableau
    # `tabs[][…]` ne sait pas regrouper. L'ordre est celui de `position`.
    onglets = params[:tabs].respond_to?(:each_pair) ? params[:tabs].to_unsafe_h.map { |id, e| e.to_h.slice("name", "enabled", "position").merge("id" => id) }.sort_by { |e| e["position"].to_i } : nil
    retirer_image = params.dig(:project, :remove_icon) == "1" && permitted[:icon].blank?
    enregistre = Project.transaction do
      next false unless project.update(permitted)

      project.apply_tabs!(onglets) if onglets
      project.icon.purge if retirer_image && project.icon.attached?
      true
    rescue ActiveRecord::RecordInvalid => e
      project.errors.add(:base, e.record.errors.full_messages.to_sentence)
      raise ActiveRecord::Rollback
    end
    if enregistre
      record_rename_event(project, ancien_nom)
      # 2026-10-28 (Michael) — « quand on met un projet à jour, on s'attend à y
      # revenir ». Archiver compris (comme Basecamp) : la page du projet dit
      # « Projet archivé » et offre « Désarchiver » en un clic.
      notice = archive_demande && project.archived? ? t("flash.projects.archived") : t("flash.projects.updated")
      redirect_to(canal_a_rouvrir(project) || project, notice: notice)
    else
      redirect_back fallback_location: project_path(project),
                    alert: t("flash.projects.update_failed", errors: project.errors.full_messages.to_sentence)
    end
  end

  # #807 — « Archive or Delete » de Basecamp, côté Delete : le projet part à la
  # corbeille du hub, d'où un admin peut le ressortir. Réservé aux ADMINS du hub :
  # jeter un projet emporte tout ce qu'il contient hors de la vue de toute
  # l'équipe, ce n'est pas un geste de membre. La confirmation est portée par le
  # menu (règle Michael du 2026-08-05) ; le refus, lui, est vérifié ici — une
  # règle qui ne vit qu'en HTML n'est pas une règle.
  def move_to_trash
    return head :forbidden unless current_membership&.admin?
    # #904 — jamais le QG. Le menu ne le propose plus, mais une règle qui ne vit
    # qu'en HTML n'est pas une règle : le modèle lève, on le dit ici.
    return refuser_hq if @project.hq?

    @project.trash!
    redirect_to root_path, notice: t("flash.projects.trashed", name: @project.name)
  end

  # #809 — « Save as a project template » de Basecamp : le projet est COPIÉ en
  # modèle. Le menu basculait `is_template` sur le projet LUI-MÊME — il quittait
  # la grille d'accueil, et il fallait comprendre que « enregistrer comme modèle »
  # voulait dire « transformer ce projet en modèle et le perdre de vue ». Ici
  # l'original ne bouge pas : on repart de lui, on ne le sacrifie pas.
  def save_as_template
    # #904 — le QG ne se copie pas : `create_from_template` recopie `kind:` et un
    # second `hq` est refusé par la validation. Sans cette garde, l'utilisateur
    # récoltait une 500 en un clic.
    return refuser_hq if @project.hq?

    modele = Project.create_from_template(@project, hub: current_hub,
                                          name: t("ui.template_copy_name", name: @project.name),
                                          creator: Current.user)
    modele.update!(is_template: true)
    redirect_to hub_settings_templates_path, notice: t("flash.projects.saved_as_template", name: modele.name)
  end

  # ISC-596 — retirer l'image du projet : l'affichage retombe sur la pastille
  # d'initiale colorée par pôle (le défaut historique). Même résolution que
  # `update` (hub courant) — la pose passe, elle, par `update` (`project[:icon]`).
  def remove_icon
    @project.icon.purge
    redirect_back fallback_location: project_path(@project), notice: t("flash.projects.icon_removed")
  end

  # « Projets archivés » du hub : l'écran est dans l'app React
  # (`/app/projets/archives`). `folder_id` est résolu dans le hub courant avant la
  # redirection : un id étranger reste un 404, pas une fuite.
  def archives
    dossier = current_hub.folders.find(params[:folder_id]) if params[:folder_id].present?
    redirect_to dossier ? "/app/projets/archives?dossier=#{dossier.id}" : "/app/projets/archives"
  end

  # #904 — le refus se VOIT : on revient d'où l'on vient avec une alerte, jamais
  # une trace. Les trois gestes protégés partagent le même message.
  def refuser_hq
    redirect_back fallback_location: project_path(@project), alert: t("flash.projects.hq_protected")
  end

  private

  # Le bandeau d'un canal archivé désarchive le projet et RAMÈNE au canal
  # (Michael, 2026-10-07). Le salon est cherché DANS ce projet : un id venu
  # d'ailleurs ne mène nulle part, et aucun chemin n'est recopié du client.
  def canal_a_rouvrir(project)
    id = params[:canal].presence
    salon = id && Recording.where(bucket_id: project.id, recordable_type: "Campfire").find_by(id: id)
    salon && Messagerie::Liens.salon(salon)
  end

  # ISC-1075 — « bien classés, bien organisés, éventuellement par dossier ».
  # Le dossier (`Folder`) d'abord, parce que c'est le rangement que l'équipe a
  # posé elle-même et qu'elle reconnaîtra ; le TYPE (`kind`) ensuite, pour tout ce
  # qui n'est dans aucun dossier — sinon la moitié de l'annuaire retomberait dans
  # un fourre-tout « Sans dossier » qui n'aide personne.
  #
  # Les dossiers gardent l'ordre POSÉ À LA MAIN (`Folder.ordered`, #824) et
  # précèdent les groupes de type : un rangement explicite passe avant un
  # rangement déduit.
  def grouper_pour_annuaire(projets)
    par_dossier = projets.group_by(&:folder_id)
    groupes = current_hub.folders.ordered.filter_map do |dossier|
      lot = par_dossier[dossier.id]
      next if lot.blank?

      { key: "folder-#{dossier.id}", label: dossier.name, icon: dossier.icon.presence, projects: lot }
    end
    sans_dossier = par_dossier[nil].to_a.group_by(&:kind)
    groupes + Project::KINDS.filter_map do |kind|
      lot = sans_dossier[kind]
      next if lot.blank?

      { key: "kind-#{kind}", label: t("enums.project_kind.#{kind}", default: kind), icon: nil, projects: lot }
    end
  end

  # La lentille d'origine reprend la main si le projet créé est bien de son
  # ressort — sinon on retombe sur la page du projet, qui marche toujours.
  def after_create_path(project)
    guard = RETURN_LENSES[params[:return_to]]
    return project unless guard&.call(project)

    case params[:return_to]
    when "conceptio" then project_conception_path(project)
    when "academio"  then helpers.training_path(project)
    else project
    end
  end

  # #806 — le renommage LAISSE UNE TRACE. Un projet qui change de nom sans rien
  # dire, c'est l'équipe qui cherche « Verger nord » le lendemain sans savoir
  # qu'il s'appelle « Verger Est » ni qui l'a décidé. L'ancien nom voyage dans
  # `details` : la trace doit rester lisible même une fois le nom re-changé.
  # Rien n'est écrit quand le nom n'a pas bougé — une sauvegarde de description
  # n'est pas un renommage.
  # La trace vit au MODÈLE (`Project#record_rename!`) : l'API renomme aussi.
  def record_rename_event(project, ancien_nom)
    project.record_rename!(from: ancien_nom, actor: Current.user)
  end

  def require_manageable_project
    return unless @project.settings_restricted_for?(Current.user)

    redirect_to project_path(@project), alert: t("flash.projects.settings_admins_only")
  end

  def set_project
    @project = current_hub.projects.find(params[:id])
    head :not_found unless visible?(@project)
  end

  # #1170 (ISC-1071) — LA PORTE ÉLARGIE, et elle seule. Décision Michael du
  # 2026-09-09 : « si je clique sur un événement et que j'arrive dans un projet
  # dont je ne suis pas membre, je dois quand même pouvoir le voir, et toutes les
  # données du projet — il n'y aurait pas de projet secret dans Terranova. »
  #
  # `@read_only` est posé ICI, une fois, et se lit dans toutes les vues : il dit
  # « tu peux voir, tu ne peux pas écrire ». Ce n'est PAS la frontière — celle-ci
  # est au modèle (`Project#writable_by?`, `ProjectWriteGuarded`) ; c'est ce qui
  # évite de proposer des gestes qui répondront 403.
  #
  # Ce qui reste fermé à tout le monde : la corbeille (#807) et les gabarits,
  # exclus par `readable_in_hub` lui-même.
  def projet_a_son_accueil_react?
    params[:ancienne].blank? && !impersonating? && !@project.is_template? && !@project.academy?
  end

  def set_openable_project
    @project = openable_projects.find_by(id: params[:id])
    return head :not_found if @project.nil?

    @read_only = project_read_only?(@project)
  end

  # #807 — un projet À LA CORBEILLE n'est visible de personne, pas même d'un
  # admin : sa page, son édition, sa corbeille interne et ses archives répondent
  # 404. Le seul chemin qui y mène est l'Adminland, qui interroge la corbeille
  # sans passer par ici. Miroir Ruby exact de l'exclusion posée en SQL sur
  # `Project.accessible_to`.
  # Vitesse (2026-10-19) — les seules cartes rendues reçoivent ce que la carte
  # lit : ses membres (les visages) et ses outils avec leur racine (les icônes
  # et le point « nouveau » du Chat, #1262).
  def precharger_les_cartes(projets)
    ActiveRecord::Associations::Preloader.new(records: projets, associations: [ :members, { tools: :root_recording } ]).call
    projets
  end

  def visible?(project)
    return false if project.trashed?

    project.access == "all_access" || project.members.include?(Current.user) || current_membership&.admin?
  end

  def project_params
    permitted = params.require(:project).permit(:name, :description, :kind, :color, :training_type_id, :time_tracking_enabled)
    # Michael, 2026-10-28 — la case « Ce projet doit avoir des timesheets » est
    # offerte à TOUT membre à la création. Basculer ensuite reste un geste
    # d'admin (#112, `update`). Sans la case, le défaut du modèle s'applique
    # (un design naît pointable, #1284).
    # L'activité du catalogue ne vaut que pour une session (kind academy), et que
    # du hub courant — un id d'ailleurs est ignoré plutôt que refusé.
    if permitted.key?(:training_type_id)
      type = current_hub.training_types.find_by(id: permitted[:training_type_id])
      permitted[:training_type_id] = (type && permitted[:kind] == "academy") ? type.id : nil
    end
    # #731 — `hq` ne se choisit pas au formulaire (il n'y est plus proposé) ; un
    # POST forgé retombe sur `circle` plutôt que de faire naître un second QG.
    permitted[:kind] = "circle" if permitted[:kind] == "hq"
    # Michael, 2026-10-28 — même garde pour `academy` hors d'Academy : le
    # formulaire de Projecto ne la propose plus, un POST forgé n'en fait pas une.
    permitted[:kind] = "circle" if permitted[:kind] == "academy" && params[:return_to] != "academio"
    permitted
  end

  # 1176 — installe les outils cochés au picker (bornés à la liste autorisée).
  def install_picked_tools(project)
    picked = Array(params[:tools]).map(&:to_s) & Project.pickable_tools(current_hub).keys
    # Pas de `name:` → l'outil prend son titre FR canonique (défaut d'install_tool!).
    picked.each { |kind| project.install_tool!(kind: kind, creator: Current.user) }
  end
end
