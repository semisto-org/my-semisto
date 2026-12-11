require "test_helper"

class SearchWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Budget annuel", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "Réunion budget lundi")
  end

  test "global search finds projects and recordings by name/title" do
    get search_path(ancienne: 1, q: "budget")
    assert_response :success
    assert_match "Budget annuel", response.body
    assert_match "Réunion budget lundi", response.body
  end

  # 1097 — la barre de facettes (filtres) est exposée et le filtre par outil opère.
  test "la recherche expose la barre de facettes et filtre par outil" do
    get search_path(ancienne: 1, q: "budget")
    assert_response :success
    assert_select "[data-testid=search-facets]", 1
    assert_select "[data-testid=facet-tool-all]", 1
    assert_select "[data-testid=facet-tool]", 8 # messages, todos, cards, files, events, checkins, chats, comments
    assert_select "[data-testid=search-sort]", 1

    # Filtre tool=messages : le message ressort.
    get search_path(ancienne: 1, q: "budget", tool: "messages")
    assert_response :success
    assert_match "Réunion budget lundi", response.body

    # Filtre tool=cards : le message (un Message) ne ressort plus dans les contenus.
    get search_path(ancienne: 1, q: "budget", tool: "cards")
    assert_response :success
    assert_no_match(/Réunion budget lundi/, response.body)
  end

  # 1097 — 2e ligne de facettes (auteur / chats / archivés / effacer) + chips projets.
  test "la recherche expose auteur, chats, archivés, effacer et chips projets" do
    get search_path(ancienne: 1, q: "budget")
    assert_response :success
    assert_select "[data-testid=search-filters]", 1
    assert_select "[data-testid=search-author-menu]", 1
    assert_select "[data-testid=author-any]", 1
    assert_select "[data-testid=author-option]", minimum: 1     # au moins le user courant
    assert_select "[data-testid=toggle-hide-chats]", 1
    assert_select "[data-testid=toggle-archived]", 1
    # Sans facette active (défauts), pas de bouton « Effacer ».
    assert_select "[data-testid=search-clear]", 0
    # Lignes de résultat enrichies (avatar + date).
    assert_select "[data-testid=search-result]", minimum: 1
  end

  test "la page v1 demandée en ?ancienne=1 propage le paramètre à ses facettes (sinon le premier clic la quitterait)" do
    get search_path(ancienne: 1, q: "budget", person_id: users(:two).id)
    %w[facet-tool-all facet-tool toggle-hide-chats toggle-archived author-any author-option search-clear].each do |id|
      liens = css_select("a[data-testid=#{id}]")
      assert liens.any?, id
      liens.each { |a| assert_match(/ancienne=1/, a["href"], id) }
    end
  end

  test "sans ?ancienne=1, la page v1 redirige vers la recherche React, jamais de boucle" do
    get search_path(q: "budget", tool: "messages")
    assert_redirected_to "/app/recherche?hub=#{@hub.id}&outil=messages&q=budget"
  end

  test "le bouton Effacer apparaît dès qu'une facette est active et réinitialise" do
    get search_path(ancienne: 1, q: "budget", tool: "messages")
    assert_select "[data-testid=search-clear]", 1
    assert_select "a[data-testid=search-clear][href=?]", search_path(ancienne: 1, q: "budget")
  end

  test "le filtre auteur (person_id) restreint aux contenus de cet auteur" do
    other = users(:two)
    @project.project_memberships.create!(user: other)
    board = @project.install_tool!(kind: "message_board", name: "Autre board", creator: @user).root_recording
    Recording.compose!(bucket: @project, creator: other, parent: board, recordable: Message.new, title: "Budget vu par autrui")

    get search_path(ancienne: 1, q: "budget", person_id: other.id)
    assert_response :success
    assert_match "Budget vu par autrui", response.body
    assert_no_match(/Réunion budget lundi/, response.body) # créé par @user, exclu
  end

  test "le toggle Masquer les chats exclut les Campfire" do
    campfire = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user).root_recording
    campfire.update!(title: "Discussion budget")
    get search_path(ancienne: 1, q: "budget", hide_chats: "1")
    assert_response :success
    assert_select "a[data-testid=toggle-hide-chats]" # présent et actif
    assert_no_match(/Discussion budget/, response.body)
  end

  # 1176 — enrichissement des lignes : icône d'outil, libellé FR du type, extrait
  # surligné (terme en <mark>), et texte de tips.
  test "un résultat montre l'icône, le libellé FR du type, l'extrait surligné et un tip" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    msg = Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "Note interne")
    msg.recordable.update!(body: "<div>Le prévisionnel budget 2026 est prêt à relire</div>")

    get search_path(ancienne: 1, q: "budget")
    assert_response :success
    assert_select "[data-testid=search-result-icon]", minimum: 1
    assert_match I18n.t("search.types.message"), response.body       # « Message » (FR)
    # Extrait surligné : le terme recherché est encadré de <mark>.
    assert_select "[data-testid=search-excerpt] mark", { minimum: 1 }, "terme surligné"
    assert_match "prévisionnel", response.body                        # contexte autour du match
    assert_select "[data-testid=search-tip]", 1
  end

  # ── Un résultat mène à ce qu'on a trouvé (art. 1097 / ISC-181) ─────────────

  def liste_avec_tache(nom_liste, titre_tache)
    set = @project.tools.find_by(kind: "todoset")&.root_recording ||
          @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    liste = Recording.compose!(bucket: @project, creator: @user, parent: set,
                               recordable: Todolist.new, title: nom_liste)
    Recording.compose!(bucket: @project, creator: @user, parent: liste,
                       recordable: Todo.new, title: titre_tache)
  end

  test "un résultat mène à l'élément, pas au projet qui l'héberge" do
    tache = liste_avec_tache("Préparation", "Commander le paillage")

    get search_path(ancienne: 1, q: "paillage")

    hrefs = css_select("[data-testid=search-result]").map { |a| a["href"] }
    assert_includes hrefs, todo_path(tache),
      "on cherchait une tâche : atterrir sur la page du projet oblige à la retrouver à la main"
    refute_includes hrefs, project_path(@project)
  end

  test "deux tâches de même nom se distinguent par leur liste" do
    liste_avec_tache("Préparation du terrain", "Commander le paillage")
    liste_avec_tache("Plantation d'automne", "Commander le paillage")

    get search_path(ancienne: 1, q: "paillage")

    # Sans le contenant, les deux lignes sont rigoureusement identiques : même
    # titre, même type, même projet, même auteur, même date.
    #
    # On lit le TEXTE rendu, pas le corps brut : l'apostrophe de « Plantation
    # d'automne » y est échappée en `&#39;` et un `assert_match` sur le HTML
    # échouerait sur une page pourtant correcte — ce qu'il a fait ici.
    lignes = css_select("[data-testid=search-result]").map(&:text)
    assert(lignes.any? { |l| l.include?("Préparation du terrain") })
    assert(lignes.any? { |l| l.include?("Plantation d'automne") })
  end

  # ── ISC-176 — les extras par type : heure d'événement, case + assigné ──────

  test "un événement montre son heure, un événement journée entière le dit" do
    schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
    Recording.compose!(bucket: @project, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 9, 3, 14, 30)),
                       title: "Visite paillage chantier")
    Recording.compose!(bucket: @project, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 9, 4), all_day: true),
                       title: "Journée paillage collective")

    get search_path(ancienne: 1, q: "paillage")
    assert_select "[data-testid=search-event-time]", 2
    extras = css_select("[data-testid=search-event-time]").map(&:text)
    assert(extras.any? { |e| e.include?("14") }, "l'heure de l'événement doit se lire dans le résultat")
    assert(extras.any? { |e| e.include?(I18n.t("schedule.all_day")) })
  end

  test "une tâche montre sa case (état réel) et ses assignés" do
    tache = liste_avec_tache("Préparation", "Commander le paillage")
    tache.recordable.assignees << @user
    tache.recordable.update!(completed: true)

    get search_path(ancienne: 1, q: "paillage")
    assert_select "[data-testid=search-todo-state] input[type=checkbox][checked]", 1
    assert_select "[data-testid=search-todo-assignees]", text: /#{@user.display_name}/
  end

  # ── ISC-180 (anti) — l'isolation inter-hubs de la recherche ────────────────

  test "aucun résultat d'un autre hub, même sur un terme qui matche" do
    autre = Project.create!(hub: hubs(:catalunya), name: "Budget catalan", kind: "circle", creator: @user)
    board = autre.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    Recording.compose!(bucket: autre, creator: @user, parent: board,
                       recordable: Message.new, title: "Réunion budget Barcelone")

    get search_path(ancienne: 1, q: "budget")
    assert_response :success
    assert_no_match(/Budget catalan/, response.body)
    assert_no_match(/Barcelone/, response.body)
  end

  # ── ISC-175 — la case « Inclure les projets archivés » du panneau de saut ──

  test "le panneau de saut porte la case des projets archivés, dans le form de recherche" do
    get search_path(ancienne: 1, q: "budget")
    # Sur un écran du cadre, le panneau de saut est rendu deux fois (barre
    # latérale sur grand écran, en-tête sur téléphone) : chacun porte SA case.
    formulaires = css_select("form[action='#{search_path}']")
    assert_operator formulaires.size, :>=, 1
    formulaires.each { |f| assert_equal 1, f.css("[data-testid=jump-include-archived]").size }
  end

  test "le contenant ne s'affiche pas quand il n'apprend rien" do
    get search_path(ancienne: 1, q: "budget")

    # Le parent d'un message EST son message board : le répéter après « Message »
    # ajoute du bruit sans information.
    lignes = css_select("[data-testid=search-result]").map(&:text)
    assert lignes.any?
    refute(lignes.any? { |l| l.include?("Annonces") },
      "le parent d'un message EST son message board : le répéter après « Message » ajoute du bruit")
  end

  # --- #801 : la recherche atteint le chat et les pings -----------------------

  def salon(projet = @project, nom: "Chat")
    projet.install_tool!(kind: "campfire", name: nom, creator: @user).root_recording
  end

  test "#801 — une ligne de chat est trouvée, avec extrait, auteur, date et lien-ancre" do
    chat = salon
    ligne = chat.recordable.lines.create!(creator: @user, body: "On décide le sarrasin en deuxième rotation")

    get search_path(ancienne: 1, q: "sarrasin")
    assert_response :success
    assert_select "[data-testid=search-conversations]", 1
    assert_select "[data-testid=search-conversation-result]", 1
    # Le lien mène à LA LIGNE, pas au salon en général : une conversation de six
    # mois sans ancre, c'est un résultat qu'il faut re-chercher à la main.
    assert_select "[data-testid=search-conversation-result][href=?]",
      Messagerie::Liens.salon(chat, message: ligne.id)
    assert_select "[data-testid=search-conversation-excerpt]", /sarrasin/i
    assert_match @user.display_name, response.body
  end

  test "#801 — le corps RICHE d'une ligne est trouvé lui aussi" do
    chat = salon
    chat.recordable.lines.create!(creator: @user, rich_body: "<div>Le paillage de <em>miscanthus</em> arrive jeudi</div>")

    get search_path(ancienne: 1, q: "miscanthus")
    assert_response :success
    assert_select "[data-testid=search-conversation-result]", 1
  end

  test "#801 — la recherche est insensible aux accents, comme partout" do
    chat = salon
    chat.recordable.lines.create!(creator: @user, body: "On replante le sureau à l'entrée du verger")

    get search_path(ancienne: 1, q: "entree")
    assert_response :success
    assert_select "[data-testid=search-conversation-result]", 1
  end

  test "#801 — un non-membre du projet ne voit PAS la ligne de chat" do
    chat = salon
    chat.recordable.lines.create!(creator: @user, body: "sarrasin2027 est le mot de passe du wifi")

    dehors = User.create!(email_address: "dehors-801@terranova.test", full_name: "Dora Dehors",
                          kind: "human", password: "password")
    Membership.create!(user: dehors, hub: @hub, role: "member")
    sign_in_as dehors
    post switch_hub_path(@hub)

    get search_path(ancienne: 1, q: "sarrasin2027")
    assert_response :success
    assert_select "[data-testid=search-conversation-result]", 0
    # Le terme cherché est RÉAFFICHÉ par la page (titre, champ de recherche) : ce
    # qui prouve l'absence de fuite, c'est le mot voisin du corps, qui n'a aucune
    # raison d'apparaître si rien n'a filtré.
    assert_no_match(/mot de passe du wifi/, response.body)
  end

  test "#801 — isolation inter-hubs : la ligne d'un autre hub ne remonte jamais" do
    autre_hub = hubs(:catalunya)
    autre_projet = Project.create!(hub: autre_hub, name: "Ailleurs", kind: "circle", creator: @user)
    autre_projet.project_memberships.create!(user: @user)
    autre_chat = autre_projet.install_tool!(kind: "campfire", name: "Chat", creator: @user).root_recording
    autre_chat.recordable.lines.create!(creator: @user, body: "sarrasin2027 est le secret de catalunya")

    # Session posée sur wallonie — la ligne vit dans l'autre hub, et l'utilisateur
    # est membre des DEUX : seule l'isolation de hub l'écarte.
    get search_path(ancienne: 1, q: "sarrasin2027")
    assert_response :success
    assert_select "[data-testid=search-conversation-result]", 0
    assert_no_match(/secret de catalunya/, response.body)
  end

  test "#801 — un message de ping remonte pour son PARTICIPANT" do
    autre = users(:two)
    Membership.find_or_create_by!(user: autre, hub: @hub) { |m| m.role = "member" }
    conversation = PingConversation.one_on_one(hub: @hub, users: [ @user, autre ])
    message = conversation.ping_messages.create!(creator: autre, body: "Tu passes pour le sarrasin jeudi ?")

    get search_path(ancienne: 1, q: "sarrasin")
    assert_response :success
    assert_select "[data-testid=search-conversation-result]", 1
    assert_select "[data-testid=search-conversation-result][href=?]",
      Messagerie::Liens.direct(conversation, message: message.id)
  end

  test "#801 — un ping ne remonte PAS pour qui n'y participe pas" do
    autre = users(:two)
    tiers = User.create!(email_address: "tiers-801@terranova.test", full_name: "Tim Tiers",
                         kind: "human", password: "password")
    [ autre, tiers ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    conversation = PingConversation.one_on_one(hub: @hub, users: [ autre, tiers ])
    conversation.ping_messages.create!(creator: autre, body: "sarrasin2027, et ça reste entre nous")

    # @user est membre du hub mais PAS de cette conversation.
    get search_path(ancienne: 1, q: "sarrasin2027")
    assert_response :success
    assert_select "[data-testid=search-conversation-result]", 0
    assert_no_match(/reste entre nous/, response.body)
  end

  test "#801 — « masquer les chats et les pings » exclut ces résultats" do
    chat = salon
    chat.recordable.lines.create!(creator: @user, body: "Rendez-vous au sarrasin")

    get search_path(ancienne: 1, q: "sarrasin")
    assert_select "[data-testid=search-conversation-result]", 1

    get search_path(ancienne: 1, q: "sarrasin", hide_chats: "1")
    assert_response :success
    assert_select "[data-testid=search-conversations]", 0
    assert_select "[data-testid=search-conversation-result]", 0
  end

  test "#801 — la facette « Chats » garde les conversations, les autres les écartent" do
    chat = salon
    chat.recordable.lines.create!(creator: @user, body: "Rendez-vous au sarrasin")

    get search_path(ancienne: 1, q: "sarrasin", tool: "chats")
    assert_select "[data-testid=search-conversation-result]", 1

    get search_path(ancienne: 1, q: "sarrasin", tool: "todos")
    assert_select "[data-testid=search-conversation-result]", 0
  end

  test "#801 — le filtre par auteur s'applique aussi aux conversations" do
    autre = users(:two)
    @project.project_memberships.find_or_create_by!(user: autre)
    chat = salon
    chat.recordable.lines.create!(creator: autre, body: "Le sarrasin arrive jeudi")

    get search_path(ancienne: 1, q: "sarrasin", person_id: autre.id)
    assert_select "[data-testid=search-conversation-result]", 1

    get search_path(ancienne: 1, q: "sarrasin", person_id: @user.id)
    assert_select "[data-testid=search-conversation-result]", 0
  end

  test "#801 — restreindre à un projet écarte les pings, qui n'appartiennent à aucun" do
    autre = users(:two)
    Membership.find_or_create_by!(user: autre, hub: @hub) { |m| m.role = "member" }
    conversation = PingConversation.one_on_one(hub: @hub, users: [ @user, autre ])
    conversation.ping_messages.create!(creator: autre, body: "Ping sur le sarrasin")
    chat = salon
    chat.recordable.lines.create!(creator: @user, body: "Chat sur le sarrasin")

    get search_path(ancienne: 1, q: "sarrasin")
    assert_select "[data-testid=search-conversation-result]", 2

    get search_path(ancienne: 1, q: "sarrasin", project_ids: [ @project.id ])
    assert_select "[data-testid=search-conversation-result]", 1,
      "un ping n'appartient à aucun projet : le restreindre à un projet l'écarte"
  end

  test "#801 — le libellé du filtre annonce les messages directs, plus seulement les chats" do
    get search_path(ancienne: 1, q: "sarrasin")
    assert_select "[data-testid=toggle-hide-chats]", text: I18n.t("ui.search_hide_chats")
    assert_match(/messages directs/i, I18n.t("ui.search_hide_chats"))
  end
end
