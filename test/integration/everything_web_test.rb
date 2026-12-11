require "test_helper"

# Everything (#28, Basecamp art. 1162, ISC-46) — l'agrégation inter-projets du
# contenu du hub, antichronologique, bornée à ce que la personne connectée a le
# droit de voir (isolation de hub + accès projet).
#
# #772 — elle ne vit plus sur `/everything`, devenu un LANCEUR à quatre cartes :
# elle vit sur les quatre écrans derrière. Ces tests suivent le contenu là où il
# est allé — l'agrégation, son ordre, ses portes et son filtre sont exactement
# les mêmes garanties qu'avant, à une adresse près.
class EverythingWebTest < ActionDispatch::IntegrationTest
  setup do
    # `two` is a NON-admin member of wallonie — so project-access scoping is
    # actually exercised (admins bypass it in Recording.visible_to).
    @user = users(:two)
    @admin = users(:one)
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)

    sign_in_as @user
    post switch_hub_path(@hub)

    # A project the user IS a member of — its content must show.
    @project = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @inbox = @project.install_tool!(kind: "inbox", name: "Email Forwards", creator: @user).root_recording
    @qn = @project.install_tool!(kind: "questionnaire", name: "Check-ins", creator: @user).root_recording

    # Controlled timestamps so order is deterministic (newest → oldest):
    #   message (now) > document (-1h) > comment (-2h) > answer (-3h) > forward (-4h)
    @message  = compose(Message.new, "Réunion budget", parent: @board, at: 0.minutes.ago)
    @document = compose(Document.new, "Charte du jardin", parent: @vault, at: 1.hour.ago)

    question  = compose(Question.new(frequency: "weekly"), "Comment ça va ?", parent: @qn, at: 5.hours.ago)
    @comment  = compose(Comment.new, "Bien noté", parent: @message, at: 2.hours.ago)
    @answer   = compose(Answer.new, "Tout roule", parent: question, at: 3.hours.ago)
    @forward  = compose(InboxForward.new(subject: "Devis fournisseur"), "Devis fournisseur", parent: @inbox, at: 4.hours.ago)
  end

  # ── Le lanceur : quatre cartes, et rien du contenu ────────────────────────
  test "le lanceur rend exactement quatre cartes, sans contenu agrégé" do
    get everything_path(ancienne: 1)
    assert_response :success

    assert_select "[data-testid=everything-launcher] a", 4
    %w[messages files tasks comments].each do |key|
      assert_select "[data-testid=everything-card-#{key}][href=?]", send("everything_#{key}_path", ancienne: 1), 1
      # `assert_select` et non `assert_match` : « docs et fichiers » sort échappé
      # en `&amp;` dans le corps, et une comparaison de chaîne brute échouerait
      # sur un libellé parfaitement correct.
      assert_select "[data-testid=everything-card-#{key}] h2", text: I18n.t("everything.screens.#{key}.title")
      assert_select "[data-testid=everything-card-#{key}] p", text: I18n.t("everything.screens.#{key}.subtitle")
    end

    # Le lanceur ne montre AUCUN élément : c'est un aiguillage, pas une page.
    assert_select "[data-testid=everything-row]", 0
    assert_no_match "Réunion budget", response.body
    assert_no_match "Charte du jardin", response.body
  end

  # ── Le contenu a déménagé, il n'a pas disparu ─────────────────────────────
  test "chaque écran agrège son type, et rien ne s'est perdu en chemin" do
    get everything_messages_path(ancienne: 1)
    assert_match "Réunion budget", response.body
    # `InboxForward` n'avait pas de carte à lui : il se lit avec les messages,
    # faute de quoi passer de sept sections à quatre en aurait perdu un type.
    assert_match "Devis fournisseur", response.body

    get everything_files_path(ancienne: 1)
    assert_match "Charte du jardin", response.body

    get everything_comments_path(ancienne: 1)
    assert_match "Bien noté", response.body
    # Idem pour la réponse de check-in.
    assert_match "Tout roule", response.body
  end

  # ── Antichronologique, dans son écran ─────────────────────────────────────
  test "items within a screen are reverse-chronological" do
    compose(Message.new, "Ancien message", parent: @board, at: 10.hours.ago)
    compose(Message.new, "Nouveau message", parent: @board, at: 1.minute.ago)

    get everything_messages_path(ancienne: 1)
    assert_response :success

    pos_newer = response.body.index("Nouveau message")
    pos_older = response.body.index("Ancien message")
    assert pos_newer && pos_older, "both messages should render"
    assert pos_newer < pos_older, "newer message must appear before older one"
  end

  # ── Hub isolation: another hub's content never leaks ──────────────────────
  test "content from another hub is not shown" do
    foreign = Project.create!(hub: @other_hub, name: "Cercle CAT", kind: "circle", creator: @user)
    foreign.project_memberships.create!(user: @user)
    foreign_board = foreign.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    compose(Message.new, "Secret catalan", parent: foreign_board, at: 0.minutes.ago, bucket: foreign)

    # Quatre écrans, c'est quatre portes : on les éprouve TOUTES.
    ecrans.each do |chemin|
      get chemin
      assert_response :success
      assert_no_match "Secret catalan", response.body
    end
  end

  # ── Project access: an invite-only project the user can't access is hidden ─
  test "content from an inaccessible project is not shown" do
    locked = Project.create!(hub: @hub, name: "Projet privé", kind: "circle",
                             creator: @admin, access: "invite_only")
    # @user (non-admin) is NOT a member of `locked`.
    locked.project_memberships.find_or_create_by!(user: @admin)
    # #1170 — le décor est écrit par @admin, membre du projet fermé.
    ecrire_en_tant_que(@admin) do
      locked_board = locked.install_tool!(kind: "message_board", name: "Annonces", creator: @admin).root_recording
      compose(Message.new, "Donnée confidentielle", parent: locked_board, at: 0.minutes.ago, bucket: locked)
    end

    ecrans.each do |chemin|
      get chemin
      assert_response :success
      assert_no_match "Donnée confidentielle", response.body
    end
  end

  # ── all_access projects ARE visible even without membership ────────────────
  test "content from an all_access project is shown to any hub member" do
    open_project = Project.create!(hub: @hub, name: "Projet ouvert", kind: "circle",
                                   creator: @admin, access: "all_access")
    open_board = open_project.install_tool!(kind: "message_board", name: "Annonces", creator: @admin).root_recording
    compose(Message.new, "Annonce publique", parent: open_board, at: 0.minutes.ago, bucket: open_project)

    get everything_messages_path(ancienne: 1)
    assert_response :success
    assert_match "Annonce publique", response.body
  end

  # ── Person filter restricts to one creator ────────────────────────────────
  test "person filter restricts content to the selected creator" do
    # A message by the admin, in an all_access project the user can see.
    open_project = Project.create!(hub: @hub, name: "Projet ouvert", kind: "circle",
                                   creator: @admin, access: "all_access")
    open_board = open_project.install_tool!(kind: "message_board", name: "Annonces", creator: @admin).root_recording
    compose(Message.new, "Message admin", parent: open_board, at: 0.minutes.ago, bucket: open_project, creator: @admin)

    # Le filtre a suivi sur les écrans : sans lui, il aurait disparu avec la
    # page agrégée alors qu'il ne coûtait rien à emporter.
    get everything_messages_path(ancienne: 1)
    assert_match "Réunion budget", response.body
    assert_match "Message admin", response.body
    assert_select "[data-testid=everything-person-filter]", 1

    get everything_messages_path(ancienne: 1, person_id: @user.id)
    assert_response :success
    assert_match "Réunion budget", response.body
    assert_no_match "Message admin", response.body
  end

  private

  # Les quatre destinations. Une porte oubliée est une fuite : les tests d'accès
  # les parcourent toutes plutôt que d'en échantillonner une.
  def ecrans
    [ everything_messages_path(ancienne: 1), everything_files_path(ancienne: 1),
      everything_tasks_path(ancienne: 1), everything_comments_path(ancienne: 1) ]
  end

  # Compose a recording with a controlled creation timestamp and (optional)
  # body, so feed ordering and content assertions are deterministic.
  def compose(recordable, title, parent:, at:, bucket: @project, creator: @user)
    rec = Recording.compose!(bucket: bucket, creator: creator, parent: parent,
                             recordable: recordable, title: title)
    rec.recordable.update!(body: title) if rec.recordable.respond_to?(:body)
    rec.update_columns(created_at: at, updated_at: at)
    rec
  end
end
