require "application_system_test_case"

# La Messagerie, AU NAVIGATEUR (vue « façon Slack », 2026-10-05). Ce que
# l'intégration ne peut pas prouver : que la My Bar y mène, que la recherche
# filtre la colonne, que le « + » ouvre une conversation, que le fil reçoit en
# direct ce que l'autre écrit, que les avatars sont bien carrés, et que tout
# tient au téléphone, une colonne à la fois.
class MessagerieSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")

    @amis = 3.times.map do |i|
      u = User.create!(email_address: "ami#{i}-messagerie@terranova.test",
                       password: "password-ami-1234", full_name: "Ami#{i} Dupont")
      Membership.create!(user: u, hub: @hub, role: "member")
      u
    end
    @conversation = PingConversation.one_on_one(hub: @hub, users: [ @user, @amis.first ])

    dossier = Folder.create!(hub: @hub, name: "Projets clients")
    @projet = Project.create!(hub: @hub, name: "Verger Dupont", kind: "circle", creator: @user, folder: dossier)
    @projet.project_memberships.find_or_create_by!(user: @user)
    outil = @projet.tools.find_by(kind: "campfire") || @projet.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    @salon = outil.root_recording
  end

  # Depuis le 2026-10-07, le clic sur l'icône de la My Bar ouvre la Messagerie
  # EN PANNEAU (`messagerie_panneau_test.rb`) ; l'adresse, elle, reste une page
  # entière — liens directs, notifications, app Mac.
  test "la Messagerie en pleine page, et la recherche filtre la colonne" do
    sign_in_as @user
    visit messagerie_path(nouveau: 1)
    assert_selector "[data-testid=messagerie-sommaire]", wait: ATTENTE_SERVEUR
    assert_equal messagerie_path, current_path

    assert_selector "[data-testid=messagerie-canal]", text: "Verger Dupont"
    assert_selector "[data-testid=messagerie-direct]", text: "Ami0"

    find("[data-testid=messagerie-recherche]").set("verger")
    assert_selector "[data-testid=messagerie-canal]", text: "Verger Dupont"
    assert_no_selector "[data-testid=messagerie-direct]"
    find("[data-testid=messagerie-recherche]").set("")
    assert_selector "[data-testid=messagerie-direct]", text: "Ami0"

    screenshot_responsive("messagerie-accueil")
  end

  test "le « + » démarre un message direct qui s'ouvre dans la Messagerie" do
    sign_in_as @user
    visit messagerie_path
    find("[data-testid=messagerie-nouveau-direct] summary").click
    assert_selector "[data-testid=ping-composer-form]", wait: ATTENTE_SERVEUR

    # Le panneau tient dans la colonne et rien ne le recouvre : ancré au « + »,
    # il débordait sous la conversation, cases et bouton coupés (2026-10-05).
    debord = page.evaluate_script(<<~JS)
      (() => {
        const colonne = document.querySelector("[data-testid=messagerie-colonne]").getBoundingClientRect()
        const panneau = document.querySelector("[data-testid=ping-composer-form]").getBoundingClientRect()
        const bouton = document.querySelector("[data-testid=ping-composer-send]")
        bouton.scrollIntoView({ block: "nearest" })
        const b = bouton.getBoundingClientRect()
        const dessus = document.elementFromPoint(b.left + b.width / 2, b.top + b.height / 2)
        return { droite: panneau.right - colonne.right, gauche: colonne.left - panneau.left, bouton_visible: bouton.contains(dessus) }
      })()
    JS
    assert_operator debord["droite"], :<=, 0, "le panneau déborde à droite de la colonne"
    assert_operator debord["gauche"], :<=, 0, "le panneau déborde à gauche de la colonne"
    assert debord["bouton_visible"], "le bouton « Pinguer ! » est recouvert"

    check "sidebar_ping_user_#{@amis.last.id}", allow_label_click: true
    js_submit "[data-testid=ping-composer-send]"

    assert_selector "[data-testid=messagerie-panneau] [data-testid=ping-room]", wait: ATTENTE_SERVEUR
    assert_match %r{\A/messaging/pings/\d+\z}, current_path
  end

  test "le fil d'un canal reçoit en direct, avec des avatars carrés et sans « Répondre »" do
    sign_in_as @user
    visit messagerie_salon_path(@salon)
    assert_selector "[data-testid=messagerie-panneau] [data-testid=chat-room]", wait: ATTENTE_SERVEUR

    ligne = @salon.recordable.lines.create!(creator: @amis.first, body: "Ça pousse !")
    assert_selector "#campfire_line_#{ligne.id}", text: "Ça pousse !", wait: ATTENTE_SERVEUR

    rayon = page.evaluate_script(<<~JS)
      getComputedStyle(document.querySelector("#campfire_line_#{ligne.id} .tn-avatar")).borderRadius
    JS
    assert_equal "6px", rayon, "un avatar carré à léger arrondi, comme Slack"

    find("#campfire_line_#{ligne.id}").hover
    assert_no_selector "[data-testid=campfire-line-reply]", visible: true
    screenshot_responsive("messagerie-salon")
  end

  test "au téléphone, une colonne à la fois et « ← » ramène à la liste" do
    sign_in_as @user
    visit messagerie_path
    en_mobile do |viewport|
      assert_equal 390, viewport
      visit messagerie_path
      assert_selector "[data-testid=messagerie-sommaire]", wait: ATTENTE_SERVEUR
      assert_no_selector "[data-testid=messagerie-accueil]"

      find("[data-testid=messagerie-direct]", text: "Ami0").click
      assert_selector "[data-testid=ping-room]", wait: ATTENTE_SERVEUR
      assert_no_selector "[data-testid=messagerie-sommaire]"

      find("[data-testid=messagerie-entete] a", text: "←").click
      assert_selector "[data-testid=messagerie-sommaire]", wait: ATTENTE_SERVEUR
    end
  end

  test "la Messagerie occupe tout l'espace entre la barre du haut et la My Bar" do
    sign_in_as @user
    visit messagerie_salon_path(@salon)
    assert_selector "[data-testid=messagerie-panneau] [data-testid=chat-room]", wait: ATTENTE_SERVEUR

    cotes = page.evaluate_script(<<~JS)
      (() => {
        const m = document.querySelector("[data-testid=messagerie]").getBoundingClientRect()
        const barre = document.querySelector(".tn-my-bar").getBoundingClientRect()
        // Le bord gauche est celui de la barre latérale du cadre, quand elle est là.
        const cadre = document.querySelector("[data-testid=cadre]")
        const bord = cadre && getComputedStyle(cadre).display !== "none" ? cadre.getBoundingClientRect().right : 0
        return { gauche: m.left - bord, droite: window.innerWidth - m.right, bas: barre.top - m.bottom,
                 page: document.documentElement.scrollHeight - window.innerHeight }
      })()
    JS
    assert_in_delta 0, cotes["gauche"], 1, "collée au bord gauche (ou à la barre du cadre)"
    assert_in_delta 0, cotes["droite"], 1, "collée au bord droit"
    assert_in_delta 0, cotes["bas"], 1, "posée sur la My Bar"
    assert_operator cotes["page"], :<=, 0, "la page ne défile pas"
  end

  # Michael, 2026-10-05 : « quand Mohammad m'écrit et que je suis déjà sur la
  # conversation, la vue ne scrolle pas les nouveaux messages ».
  test "un message reçu dans la conversation ouverte s'affiche à l'écran" do
    40.times { |i| @salon.recordable.lines.create!(creator: @amis.first, body: "Ancien #{i}", created_at: (60 - i).minutes.ago) }
    40.times { |i| @conversation.ping_messages.create!(creator: @amis.first, body: "Vieux #{i}", created_at: (60 - i).minutes.ago) }
    sign_in_as @user

    visit messagerie_salon_path(@salon)
    assert_selector "#campfire_lines", wait: ATTENTE_SERVEUR
    ligne = @salon.recordable.lines.create!(creator: @amis.first, body: "Tu es là ?")
    assert_selector "#campfire_line_#{ligne.id}", wait: ATTENTE_SERVEUR
    assert_eventually(true) { a_l_ecran?("#campfire_lines", "#campfire_line_#{ligne.id}") }

    visit messagerie_ping_path(@conversation)
    assert_selector "#ping_messages", wait: ATTENTE_SERVEUR
    message = @conversation.ping_messages.create!(creator: @amis.first, body: "Et ici ?")
    assert_selector "##{ActionView::RecordIdentifier.dom_id(message)}", wait: ATTENTE_SERVEUR
    assert_eventually(true) { a_l_ecran?("#ping_messages", "##{ActionView::RecordIdentifier.dom_id(message)}") }
  end

  def a_l_ecran?(fil, element)
    page.evaluate_script(<<~JS)
      (() => {
        const f = document.querySelector("#{fil}").getBoundingClientRect()
        const e = document.querySelector("#{element}").getBoundingClientRect()
        return e.bottom <= f.bottom + 1 && e.top >= f.top - 1
      })()
    JS
  end
end
