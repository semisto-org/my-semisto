require "application_system_test_case"

# Notifs sidebar (#13, art. 1150) — chaque ligne porte l'avatar de l'acteur et un
# ••• regroupant les actions (lu/non-lu, stop). Capture desktop + mobile.
class NotifLineTest < ApplicationSystemTestCase
  setup do
    @one = users(:one)
    @two = users(:two)
    @hub = @one.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @one)
    @project.project_memberships.create!(user: @two)
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @one).root_recording
    msg = Recording.compose!(bucket: @project, creator: @one, parent: board, recordable: Message.new, title: "Sujet wallon")
    msg.subscribe!(@one)
    msg.notify!(kind: "comment", actor: @two, recipients: [ @one ])
  end

  test "a notification line shows the actor avatar and a ••• menu" do
    sign_in_as @one
    visit root_path(ancienne: 1)
    # Ouvrir la sidebar via l'événement réel (celui de Shift+S / du bouton opener) —
    # le clic Capybara sur le bouton fixe n'est pas fiable sous selenium.
    page.execute_script("document.dispatchEvent(new CustomEvent('notifications-sidebar:toggle'))")
    assert_selector "[data-testid=notifications-sidebar]:not([hidden])", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=notif-item] [data-testid=notif-avatar]"
    # #1274 (ISC-1347/1349) — DEUX ÉCARTS, et ils sont le sujet de l'issue.
    # La ligne s'ouvre désormais sur la TUILE DE FAMILLE (« le type avant
    # l'acteur », Michael 2026-09-17) et l'avatar est devenu le badge qui la
    # chevauche — d'où la tuile ajoutée à l'oracle. Et le ••• n'est plus peint en
    # permanence : il se révèle au survol, comme chez eux (art. 1150), donc il
    # est à `opacity: 0` au repos sur desktop et Selenium le déclare non affiché.
    # `visible: :all` juge sa PRÉSENCE, qui est ce que ce banc a toujours voulu
    # dire ; c'est `notif_sidebar_sans_rechargement_test` qui mesure la
    # révélation elle-même, à l'opacité.
    assert_selector "[data-testid=notif-item] [data-testid=notif-tile]"
    assert_selector "[data-testid=notif-item] [data-testid=overflow-trigger]", visible: :all
    screenshot_responsive("notif-line")
  end
end
