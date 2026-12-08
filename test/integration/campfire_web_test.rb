require "test_helper"

class CampfireWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @chat = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user).root_recording
  end

  test "post a chat line" do
    assert_difference -> { CampfireLine.count }, 1 do
      post campfire_campfire_lines_path(@chat), params: { campfire_line: { body: "Bonjour le cercle" } }
    end
    follow_redirect!
    assert_match "Bonjour le cercle", response.body
    assert_match ApplicationController.helpers.avatar_bg(@user), response.body # ligne de chat avec avatar (design)
  end

  # #596 — chaque case de la grille poste SON emoji. C'est la moitié de la
  # fonction : une grille de huit qui posterait toujours le même 🙌 serait le
  # bouton d'avant, en huit exemplaires. Le contrôleur lisait déjà
  # `params[:content]` ; ce test le prouve depuis l'URL que la vue construit.
  test "chaque emoji de la grille poste son propre contenu" do
    line = @chat.recordable.lines.create!(creator: users(:two), body: "Belle idée")

    Boost::QUICK_MENU.take(3).each do |emoji|
      post boost_campfire_campfire_line_path(@chat, line, content: emoji)
      assert_equal emoji, line.boosts.order(:created_at).last.content
    end

    assert_equal Boost::QUICK.first(8), Boost::QUICK_MENU,
      "la grille se DÉRIVE du registre : une liste recopiée diverge à la première retouche"
  end

  # #799 — la ligne d'un autre : un admin de hub la SUPPRIME, il ne la MODIFIE
  # pas. `users(:one)` est admin de wallonie (fixture `one_wallonie`), c'est donc
  # ce cas-ci que ce test exerce. Le refus pour un membre ordinaire est le test
  # suivant.
  test "#799 — un admin de hub supprime la ligne d'un autre, mais ne la modifie pas" do
    assert Membership.exists?(user_id: @user.id, hub_id: @hub.id, role: "admin"),
      "le décor suppose que users(:one) est admin du hub"
    other = @chat.recordable.lines.create!(creator: users(:two), body: "Pas touche")

    # Modifier reste l'affaire de l'auteur : réécrire les mots d'un autre sous sa
    # signature lui ferait dire ce qu'il n'a pas dit.
    patch campfire_campfire_line_path(@chat, other), params: { campfire_line: { body: "hack" } }
    assert_response :forbidden
    assert_equal "Pas touche", other.reload.body.to_s

    # Supprimer, oui : c'est le geste de modération que rien ne permettait.
    assert_difference -> { CampfireLine.count }, -1 do
      delete campfire_campfire_line_path(@chat, other)
    end
    assert_response :redirect
  end

  test "#799 — un membre ordinaire ne peut ni modifier ni supprimer la ligne d'un autre" do
    membre = User.create!(email_address: "membre-799@terranova.test", full_name: "Mia Membre",
                          kind: "human", password: "password")
    Membership.create!(user: membre, hub: @hub, role: "member")
    @project.project_memberships.create!(user: membre)
    other = @chat.recordable.lines.create!(creator: users(:two), body: "Pas touche")

    sign_in_as membre
    post switch_hub_path(@hub)

    patch campfire_campfire_line_path(@chat, other), params: { campfire_line: { body: "hack" } }
    assert_response :forbidden
    assert_no_difference -> { CampfireLine.count } do
      delete campfire_campfire_line_path(@chat, other)
    end
    assert_response :forbidden
    assert_equal "Pas touche", other.reload.body.to_s
  end

  test "#799 — le ··· d'un membre ordinaire ne montre ni Modifier ni Supprimer" do
    membre = User.create!(email_address: "membre-menu-799@terranova.test", full_name: "Mia Membre",
                          kind: "human", password: "password")
    Membership.create!(user: membre, hub: @hub, role: "member")
    @project.project_memberships.create!(user: membre)
    @chat.recordable.lines.create!(creator: users(:two), body: "Ligne d'un autre")

    sign_in_as membre
    post switch_hub_path(@hub)
    get messagerie_salon_path(@chat)
    assert_response :success
    assert_select "[data-testid=campfire-line-menu]", 1, "le ··· reste posé sur toutes les lignes (#576)"
    assert_select "[data-testid=campfire-line-delete]", 0
    assert_select "[data-testid=campfire-line-edit-form]", 0
  end

  # L'écart consigné (#799, AC 4) : un admin ne supprime PAS un ping. Une
  # conversation privée ne se modère pas de l'extérieur.
  test "#799 — un admin de hub ne supprime pas le message d'un ping" do
    autre = users(:two)
    Membership.find_or_create_by!(user: autre, hub: @hub) { |m| m.role = "member" }
    conversation = PingConversation.one_on_one(hub: @hub, users: [ @user, autre ])
    message = conversation.ping_messages.create!(creator: autre, body: "Entre nous")

    assert_no_difference -> { PingMessage.count } do
      delete ping_ping_message_path(conversation, message)
    end
    assert_response :forbidden
  end

  # Régression : un id de recording d'un AUTRE outil (ex. Message Board) doit donner
  # un 404 propre, pas un 500 (`recordable.lines` n'existe que sur Campfire). Cf. le
  # scope `of_tool("Campfire")` dans CampfiresController#show.
  test "un id de recording non-campfire renvoie 404 (pas 500)" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    get messagerie_salon_path(board)
    assert_response :not_found
  end

  # Leur composer porte un trombone entre l'emoji et le micro. Chez nous on
  # pouvait poster du texte et une note vocale, mais pas un fichier — « voilà la
  # parcelle » demandait un aller-retour par Docs et fichiers.
  test "on peut poster un fichier dans le chat" do
    fichier = Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/avatar.png"), "image/png")

    assert_difference -> { CampfireLine.count }, 1 do
      post campfire_campfire_lines_path(@chat), params: { campfire_line: { body: "", attachment: fichier } }
    end
    line = CampfireLine.order(:created_at).last
    assert line.attachment.attached?, "le fichier doit être attaché à la ligne"
    assert line.attachment_image?

    # Une ligne SANS texte reste valide quand elle porte un fichier — sinon on
    # ne pourrait pas poster une photo seule.
    assert line.persisted?

    follow_redirect!
    assert_select "[data-testid=chat-attachment-image]", 1
  end

  # Glisser-déposer (comme sur Slack) : plusieurs fichiers partent d'un coup.
  # Une ligne porte un seul fichier — le premier part avec le texte, chacun des
  # suivants devient sa propre ligne, dans l'ordre.
  test "plusieurs fichiers d'un coup : le premier avec le texte, une ligne par suivant" do
    image = Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/avatar.png"), "image/png")
    pdf = Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/document.pdf"), "application/pdf")

    assert_difference -> { CampfireLine.count }, 2 do
      post campfire_campfire_lines_path(@chat), params: { campfire_line: { body: "voilà les deux", attachments: [ "", image, pdf ] } }
    end
    premiere, seconde = CampfireLine.order(:created_at, :id).last(2)
    assert_equal "voilà les deux", premiere.body
    assert_equal "avatar.png", premiere.attachment.filename.to_s
    assert_predicate seconde.body, :blank?
    assert_equal "document.pdf", seconde.attachment.filename.to_s
    assert_equal premiere.creator, seconde.creator
  end

  test "le salon de la Messagerie accepte un dépôt de fichiers" do
    get messagerie_salon_path(@chat)
    room = css_select("[data-testid=chat-room]").first
    assert_includes room["data-controller"].to_s, "chat-drop"
    assert_includes room["data-action"].to_s, "drop->chat-drop#drop:capture"
    assert_select "[data-testid=chat-room] [data-testid=chat-drop-overlay][hidden]", 1
  end

  # « Notify me when people chat » — chez eux c'est promu dans la barre. Chez
  # nous, s'abonner à un salon ne déclenchait RIEN : la ligne de chat diffusait
  # en Turbo et réveillait Nova, et c'est tout.
  test "un salon suivi prévient ses abonnés quand quelqu'un écrit" do
    @chat.subscribe!(users(:two))

    assert_difference -> { Notification.where(recipient: users(:two), kind: "chat").count }, 1 do
      post campfire_campfire_lines_path(@chat), params: { campfire_line: { body: "on démarre à 9h" } }
    end
  end

  test "on n'est pas prévenu de ses propres lignes" do
    @chat.subscribe!(@user)

    assert_no_difference -> { Notification.where(recipient: @user, kind: "chat").count } do
      post campfire_campfire_lines_path(@chat), params: { campfire_line: { body: "je parle tout seul" } }
    end
  end

  test "qui ne suit pas le salon ne reçoit rien" do
    assert_no_difference -> { Notification.where(kind: "chat").count } do
      post campfire_campfire_lines_path(@chat), params: { campfire_line: { body: "personne n'écoute" } }
    end
  end

  test "une conversation vive ne produit qu'une notification par fenêtre" do
    # Vingt lignes en cinq minutes, ce serait vingt notifications : la fonction
    # se désactiverait d'elle-même au bout d'une journée.
    @chat.subscribe!(users(:two))

    assert_difference -> { Notification.where(recipient: users(:two), kind: "chat").count }, 1 do
      3.times { |i| post campfire_campfire_lines_path(@chat), params: { campfire_line: { body: "ligne #{i}" } } }
    end
  end
end
