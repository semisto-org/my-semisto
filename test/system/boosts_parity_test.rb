require "application_system_test_case"

# Vérification de PARITÉ Boosts (issue #12, ISC-183→190) — écran Basecamp 5 (art. 1099).
#
# Ce test n'implémente RIEN de neuf : il PROUVE l'état réel des Boosts au
# navigateur (desktop + mobile) et capture des screenshots par état. La checklist
# PASS / PARTIEL / GAP par ISC vit dans le corps de la PR ; ici on produit les
# preuves. Gestes non pilotables de façon fiable sous selenium (picker emoji OS,
# Web Push) : prouvés indirectement / signalés — jamais faussement cochés.
#
# Fix embarqué (bug fonctionnel clair) : la page « Vous avez des Boosts ! »
# (BoostsController#index, ISC-188) n'avait AUCUN template → /boosts renvoyait 406
# (ActionView::MissingTemplate) alors qu'elle est liée depuis My Bar et le menu
# profil. Vue minimale ajoutée (groupée par date + toggle 3 h ISC-189).
class BoostsParityTest < ApplicationSystemTestCase
  setup do
    @user  = users(:one)
    @other = users(:two)
    @hub   = @user.memberships.order(:created_at, :id).first.hub

    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: @other)
  end

  # ---- helpers -------------------------------------------------------------

  def seed_message(title = "Annonce")
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: title)
  end

  def seed_todo(title = "Ma tâche")
    set = @project.install_tool!(kind: "todoset", name: "Tâches", creator: @user).root_recording
    list = Recording.compose!(bucket: @project, creator: @user, parent: set, recordable: Todolist.new, title: "Liste")
    Recording.compose!(bucket: @project, creator: @user, parent: list, recordable: Todo.new, title: title)
  end

  # Ouvre le <details> de la « Boost bar » d'une tâche (fiabilité selenium — les
  # champs sont dans le DOM mais masqués tant que le details est fermé).
  def open_boost_bar
    page.execute_script(
      "Array.from(document.querySelectorAll('details')).find(d => (d.querySelector('summary')||{}).textContent && d.querySelector('summary').textContent.includes('Booster')).open = true"
    )
  end

  # ---- ISC-183/184/185/187 : la « Boost bar » d'une tâche ------------------

  test "to-do boost bar: bande quick-emoji, boost texte plafonné à 16, chips avatar+emoji cumulables (ISC-183/184/185/187)" do
    todo = seed_todo
    todo.boost!(booster: @other, content: "👏") # un boost d'autrui déjà présent (cumul)
    sign_in_as @user
    visit todo_path(todo)
    assert_selector "h1", text: "Ma tâche", wait: ATTENTE_SERVEUR

    # ISC-187 — chips cumulables avatar + emoji : le boost d'autrui s'affiche avec avatar.
    assert_selector "span[title='#{I18n.t("ui.boost_de", name: @other.display_name)}']"
    within "span[title='#{I18n.t("ui.boost_de", name: @other.display_name)}']" do
      assert_text "👏"
    end

    # ISC-184 — bouton 🚀 « Booster » ouvrant une bande de quick-emoji + une Boost bar.
    open_boost_bar
    # Bande quick-emoji (≥ 8 emojis proposés).
    assert_selector "button", text: "🔥", wait: ATTENTE_SERVEUR
    assert_selector "button", text: "🎉"
    # ISC-185 — le champ texte de la Boost bar porte le plafond 16 (maxlength) + l'indice.
    assert_selector "input[name='content'][maxlength='16']"
    assert_text I18n.t("ui.boost_max_chars", n: Boost::MAX_LENGTH)
    screenshot_responsive "boosts-01-boostbar-open"

    # Boost via un quick-emoji (🔥) → nouveau chip avatar (le mien).
    open_boost_bar
    find("button", text: "🔥").click
    assert_selector "span[title='#{I18n.t("ui.boost_de", name: @user.display_name)}']", wait: ATTENTE_SERVEUR
    within "span[title='#{I18n.t("ui.boost_de", name: @user.display_name)}']" do
      assert_text "🔥"
    end
    screenshot_responsive "boosts-02-todo-two-chips"

    # ISC-185 — un texte > 16 caractères est TRONQUÉ à 16 côté serveur (aucun 500).
    # (maxlength bloque la frappe ; on force la valeur via JS pour prouver la troncature
    #  serveur à travers le vrai formulaire.)
    open_boost_bar
    page.execute_script(
      "var f=document.querySelector(\"form input[name='content']\"); f.removeAttribute('maxlength'); f.value='ABCDEFGHIJKLMNOPQRSTUVWXYZ';"
    )
    find("form input[name='content']").native.send_keys(:return)
    assert_selector "h1", text: "Ma tâche", wait: ATTENTE_SERVEUR
    long_boost = todo.boosts.where(booster: @user).order(:created_at).last
    assert_operator long_boost.content.length, :<=, Boost::MAX_LENGTH
    assert_equal "ABCDEFGHIJKLMNOP", long_boost.content # 16 premiers caractères
  end

  # ---- ISC-186 : retrait de SON propre boost --------------------------------

  test "message boost: donner un boost, chips cumulables, retirer SON boost (pas celui d'autrui) (ISC-186/187)" do
    message = seed_message
    mine  = message.boost!(booster: @user,  content: "🙌")
    message.boost!(booster: @other, content: "🔥")
    sign_in_as @user
    visit message_path(message)
    assert_selector "h1", wait: ATTENTE_SERVEUR

    # ISC-187 — deux chips côte à côte (cumul de plusieurs boosters).
    assert_selector "[data-testid=boost-chip]", count: 2
    # ISC-186 — un seul ✕ « Remove » : le mien ; on ne retire pas le boost d'autrui.
    assert_selector "[data-testid=boost-remove]", count: 1
    screenshot_responsive "boosts-03-message-two-chips"

    # Le ✕ retire effectivement MON boost → il ne reste qu'un chip.
    find("[data-testid=boost-remove]").click
    assert_no_selector "[data-testid=boost-remove]", wait: ATTENTE_SERVEUR # mon ✕ a disparu
    assert_selector "[data-testid=boost-chip]", count: 1
    assert_nil Boost.find_by(id: mine.id)
    screenshot_responsive "boosts-04-message-after-remove"
  end

  # ---- ISC-188/189 : page « Vous avez des Boosts ! » ------------------------

  test "« Vous avez des Boosts ! » groupe par date + toggle notif 3 h (ISC-188/189)" do
    todo = seed_todo("Sujet boosté")
    message = seed_message("News boostée")
    # Deux boosts d'autrui sur deux dates distinctes → deux groupes datés.
    b_today = message.boost!(booster: @other, content: "🎉")
    b_old   = todo.boost!(booster: @other, content: "💪")
    b_old.update_column(:created_at, 3.days.ago)

    sign_in_as @user
    # Point d'entrée : le lien « Mes Boosts » du menu profil (My Bar) existe (ISC-188).
    visit root_path
    assert_selector "a[href='#{boosts_path}']", visible: :all

    visit boosts_path
    # ISC-188 — titre de la page.
    #
    # #1042 — CAUSE NOMMÉE : VRAI DÉFAUT, pas une instabilité. Le titre était
    # recopié en dur ici (« Vous avez des ») ; le 2026-09-02, 38c87434 l'a fait
    # tutoyer sans toucher au banc, et ce banc rougissait depuis, à TOUTES les
    # passes. Il s'est perdu au milieu des rouges intermittents — la
    # démonstration exacte de ce que coûte une porte qui ment.
    #
    # 790861b0 l'a réparé en recopiant la NOUVELLE chaîne : le banc rougira donc
    # au prochain passage de la plume. On assert la CLÉ — le libellé appartient
    # au design (CLAUDE.md), et un banc qui le recopie se périme par
    # construction.
    assert_text I18n.t("ui.boosts_page_title")
    # Deux groupes datés distincts.
    assert_selector "[data-testid=boost-date-group]", count: 2
    # #1040 — `boost-row` (une ligne PAR BOOST) est devenue `boost-card` (une
    # carte PAR ÉLÉMENT boosté). Ici deux éléments distincts, donc toujours deux
    # nœuds — mais le nom compte : la carte est ce qui porte le lien vers
    # l'élément, et le grouper par boost était le défaut.
    assert_selector "[data-testid=boost-card]", count: 2
    assert_text "🎉"
    assert_text "💪"
    # ISC-910 — chaque carte MÈNE à son élément. Le clic lui-même est éprouvé par
    # `boosts_page_test.rb` en intégration ; ce qui se vérifie ICI, dans un vrai
    # navigateur, c'est que le lien est bien rendu et cliquable.
    assert_selector "[data-testid=boost-card-link]", count: 2
    screenshot_responsive "boosts-05-you-have-boosts"

    # ISC-189 — toggle opt-in « toutes les 3 h » : OFF → ON → OFF.
    assert_text I18n.t("ui.boost_notify_on")
    # Soumission déterministe — le clic Selenium natif n'atteint pas le geste. La
    # mesure et la décision vivent en UN SEUL endroit :
    # `ApplicationSystemTestCase#js_click`, note #1073. Ce banc portait ici sa
    # propre copie de la parade et — juste en dessous — un `find(…).click` nu pour
    # le retour ON→OFF : c'est cette asymétrie qui le faisait rougir par
    # intermittence sur `main`. Les deux sens passent par le helper partagé.
    js_submit "[data-testid=boost-notify-toggle]"
    assert_text I18n.t("ui.boost_notify_active"), wait: ATTENTE_SERVEUR
    assert @user.reload.boost_notifications?
    screenshot_responsive "boosts-06-notify-on"

    js_submit "[data-testid=boost-notify-toggle]"
    assert_text I18n.t("ui.boost_notify_on"), wait: ATTENTE_SERVEUR
    assert_not @user.reload.boost_notifications?
  end

  # ---- ISC-183/184 : affordance chat vs ping --------------------------------

  test "affordance chat/ping : le ping expose 🚀 ; la ligne de chat n'expose AUCUN boost (ISC-183/184)" do
    sign_in_as @user

    # Ping : le composer riche expose un 🚀 Boost sur chaque message (ISC-184 ping).
    convo = PingConversation.one_on_one(hub: @hub, users: [ @user, @other ])
    convo.ping_messages.create!(creator: @other, body: "Coucou")
    visit messagerie_ping_path(convo)
    # #865 — l'affordance de boost d'un ping vit dans le menu ··· du message, pas
    # sur un bouton dédié : c'est ce qu'énonce ISC-184 (« dans Chat/Pings via
    # ••• → 🚀 Boost »). Le test visait un bouton qu'aucune vue n'a jamais rendu ;
    # il contredisait le critère qu'il prétendait prouver. Arbitrage du
    # 2026-08-24 : le menu ··· fait foi.
    assert_selector "[data-testid=ping-message-menu]", visible: :all, wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=ping-message-menu] [data-testid=ping-boost-menu-emoji]", visible: :all
    screenshot_responsive "boosts-07-ping-boost-affordance"

    # Chat (campfire) : les lignes n'exposent AUCUNE affordance de boost — GAP écran
    # documenté (le backend boost/remove_boost existe, mais rien ne le surface).
    chat_root = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user).root_recording
    chat_root.recordable.lines.create!(creator: @other, body: "Salut le chat")
    visit messagerie_salon_path(chat_root)
    assert_text "Salut le chat", wait: ATTENTE_SERVEUR
    within "[data-testid=campfire-line]", match: :first do
      assert_no_selector "button[aria-label*='oost']" # aucun bouton de boost sur une ligne de chat
      assert_no_text "🚀"
    end
    screenshot_responsive "boosts-08-chat-no-boost-affordance"
  end
end
