require "test_helper"

# #1040 — « Tu as reçu des boosts ! » (ISC-910/911).
#
# Le défaut relevé par Michael le 2026-09-02 : « Ça affiche les boosts mais on ne
# sait pas accéder à l'élément qui a été boosté. Il n'y a aucun lien. » Et une
# seconde différence avec leur écran : la page listait UN BOOST PAR LIGNE, si
# bien que trois personnes boostant le même message produisaient trois lignes qui
# se répétaient sans jamais montrer l'élément.
#
# Ce test prouve les deux, sur les TROIS natures de boostable (ISC-190) : un
# recording de la spine, une ligne de chat, un message de ping.
class BoostsPageTest < ActionDispatch::IntegrationTest
  setup do
    @user  = users(:one)
    @other = users(:two)
    @hub   = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: @other)
  end

  # ---- helpers -------------------------------------------------------------

  def seed_message(titre = "Annonce", corps: "Le verger est planté.")
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    Recording.compose!(bucket: @project, creator: @user, parent: board,
                       recordable: Message.new(body: corps), title: titre)
  end

  def seed_chat_line(corps = "On se voit à 14 h ?")
    @campfire ||= @project.install_tool!(kind: "campfire", name: "Salon", creator: @user).root_recording
    @campfire.recordable.lines.create!(creator: @user, body: corps)
  end

  def seed_ping_message(corps = "Tu passes ce soir ?")
    @conversation ||= PingConversation.one_on_one(hub: @hub, users: [ @user, @other ])
    @conversation.ping_messages.create!(creator: @user, body: corps)
  end

  # ---- ISC-910 : l'élément boosté mène quelque part ------------------------

  test "un recording boosté est cliquable et mène à SA page" do
    message = seed_message("News boostée")
    message.boost!(booster: @other, content: "🎉")

    get boosts_path
    assert_response :success
    assert_select "[data-testid=boost-card-link][href=?]", message_path(message)

    # Le lien n'est pas décoratif : il ouvre bien la page du message.
    get message_path(message)
    assert_response :success
  end

  test "une ligne de chat boostée mène à SON salon, à la hauteur de la ligne" do
    ligne = seed_chat_line
    ligne.boost!(booster: @other, content: "🔥")

    get boosts_path
    assert_response :success
    # L'ANCRE compte autant que l'écran : un salon rend ses cent dernières
    # lignes, atterrir en haut laisserait chercher le message à la main.
    assert_select "[data-testid=boost-card-link][href=?]",
                  Messagerie::Liens.salon(@campfire, message: ligne.id)
    assert_select "[data-testid=boost-card]", 1

    get messagerie_salon_path(@campfire)
    assert_response :success
    assert_select "##{'campfire_line_' + ligne.id.to_s}"
  end

  test "un message de ping boosté mène à SON fil, à la hauteur du message" do
    message = seed_ping_message
    message.boost!(booster: @other, content: "👏")

    get boosts_path
    assert_response :success
    assert_select "[data-testid=boost-card-link][href=?]",
                  Messagerie::Liens.direct(@conversation, message: message.id)

    get messagerie_ping_path(@conversation)
    assert_response :success
    assert_select "##{'ping_message_' + message.id.to_s}"
  end

  test "un boostable mis à la corbeille se rend SANS lien, avec une mention honnête" do
    message = seed_message("Message jeté")
    message.boost!(booster: @other, content: "💪")
    message.trash!

    get boosts_path
    assert_response :success
    # La carte est toujours là — le boost a bien eu lieu — mais elle ne promet
    # plus une page qu'on ne montrera pas.
    assert_select "[data-testid=boost-card]", 1
    assert_select "[data-testid=boost-card-link]", 0
    assert_select "[data-testid=boost-unreachable]", text: I18n.t("ui.boost_unreachable")
    # Et le titre reste lisible : on sait CE QU'ON a perdu.
    assert_select "[data-testid=boost-card-title]", text: /Message jeté/
  end

  # ---- ISC-911 : une carte par élément, ses boosts à côté -------------------

  test "trois boosts sur le même élément rendent UNE carte et TROIS pastilles" do
    message = seed_message("Le même message")
    troisieme = User.create!(email_address: "trois@terranova.test", password: "password-trois-9",
                             full_name: "Théo Trois", kind: "human")
    message.boost!(booster: @other, content: "🎉")
    message.boost!(booster: troisieme, content: "🔥")
    message.boost!(booster: @other, content: "👏")

    get boosts_path
    assert_response :success
    assert_select "[data-testid=boost-card]", 1
    assert_select "[data-testid=boost-badge]", 3
    # Un seul lien : c'est la CARTE qui mène à l'élément, pas chaque pastille.
    assert_select "[data-testid=boost-card-link]", 1
    assert_select "[data-testid=boost-card-link]", text: /Le même message/
  end

  test "la carte porte le type, le titre ET un extrait du contenu" do
    seed_message("Plantation d'automne", corps: "Rendez-vous samedi au verger haut avec les tuteurs.")
        .boost!(booster: @other, content: "🙌")

    get boosts_path
    assert_response :success
    assert_select "[data-testid=boost-card-type]", text: I18n.t("activerecord.models.message")
    assert_select "[data-testid=boost-card-link]", text: /Plantation d'automne/
    assert_select "[data-testid=boost-excerpt]", text: /verger haut/
  end

  test "le groupement par jour tient, du plus récent au plus ancien" do
    recent = seed_message("Récent")
    ancien = seed_message("Ancien")
    recent.boost!(booster: @other, content: "🎉")
    vieux = ancien.boost!(booster: @other, content: "💪")
    vieux.update_column(:created_at, 3.days.ago)

    get boosts_path
    assert_response :success
    assert_select "[data-testid=boost-date-group]", 2
    # L'ordre : la journée d'aujourd'hui d'abord.
    groupes = css_select("[data-testid=boost-date-group]")
    assert_match(/Récent/, groupes.first.to_s)
    assert_match(/Ancien/, groupes.last.to_s)
  end

  # ---- Sécurité : l'extrait et le titre sont du CONTENU, pas du balisage ----

  test "un titre et un corps porteurs de balisage se lisent, ils ne se rendent pas" do
    seed_message("<b>gras</b>", corps: "<div>&lt;script&gt;alert(1)&lt;/script&gt; du texte</div>")
        .boost!(booster: @other, content: "🙌")

    get boosts_path
    assert_response :success
    # Le texte est PRÉSERVÉ (il n'est pas silencieusement effacé)…
    assert_select "[data-testid=boost-card-link]", text: /<b>gras<\/b>/
    assert_select "[data-testid=boost-excerpt]", text: /<script>alert\(1\)<\/script>/
    # … et ÉCHAPPÉ : aucune de ces balises n'arrive vivante au navigateur.
    assert_not_includes response.body, "<b>gras</b>"
    assert_not_includes response.body, "<script>alert(1)</script>"
  end

  # ---- Anti-N+1 : le groupement et les liens ne coûtent pas une requête/carte -

  # Le préchargement par lot doit tenir le nombre de requêtes CONSTANT quel que
  # soit le nombre de cartes. Sans lui, chaque carte payait son recordable, son
  # corps riche, son bucket et son parent — quatre requêtes par carte.
  test "la page ne fait pas de requête par carte" do
    compter = ->(&bloc) {
      total = 0
      abonnement = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
        total += 1 unless payload[:name].to_s.in?([ "SCHEMA", "TRANSACTION" ]) || payload[:cached]
      end
      bloc.call
      ActiveSupport::Notifications.unsubscribe(abonnement)
      total
    }

    seed_message("Première").boost!(booster: @other, content: "🙌")
    base = compter.call { get boosts_path }
    assert_response :success

    8.times { |i| seed_message("Message #{i}", corps: "Corps #{i}").boost!(booster: @other, content: "🔥") }
    charge = compter.call { get boosts_path }
    assert_response :success
    assert_select "[data-testid=boost-card]", 9

    assert_operator charge, :<=, base + 2,
                    "8 cartes de plus ne doivent pas ajouter de requête par carte (#{base} → #{charge})"
  end

  # ---- Non-régression : l'état vide et la bascule 3 h ne bougent pas --------

  test "l'état vide et la bascule de notification tiennent" do
    get boosts_path
    assert_response :success
    assert_select "[data-testid=boosts-empty]", text: I18n.t("ui.boosts_page_empty")
    assert_select "[data-testid=boost-notify-toggle]", 1

    post boost_notifications_path
    assert @user.reload.boost_notifications?
  end
end
