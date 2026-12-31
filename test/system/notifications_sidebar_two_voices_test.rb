require "application_system_test_case"

# ISC-902 / ISC-903 (#1037) — LE PANNEAU, MESURÉ AU NAVIGATEUR.
#
# Le balisage est prouvé ailleurs (`SidebarTwoVoicesTest`) et l'arithmétique des
# couleurs aussi (`SidebarSurfacesContrastTest`). Ce qui ne peut se prouver qu'ici
# est ce que le navigateur CALCULE : la couleur réellement peinte sur le panneau
# et sur chaque bulle, et le côté où chaque bulle se pose — l'inversion du camp
# passe par une règle CSS, invisible au `assert_select`.
#
# Le banc pose aussi les captures avant/après jointes à la PR : un fil à DEUX
# voix, desktop et mobile 390 px. Elles sont prises AVANT les assertions —
# rejoué sur le commit de base, ce fichier produit donc les « avant » même si ses
# mesures échouent, ce qui est précisément leur raison d'être.
class NotificationsSidebarTwoVoicesTest < ApplicationSystemTestCase
  setup do
    @me   = users(:one)
    @other_one = users(:two)
    memberships = @me.memberships.order(:created_at, :id)
    @hub = memberships.first.hub
    Membership.find_or_create_by!(user: @other_one, hub: @hub).update_column(:role, "member")

    @conv = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    # LE FIL À DEUX VOIX. Sans un message reçu ET un message envoyé, la capture
    # ne montre rien de ce que l'issue demande de voir.
    @received   = @conv.ping_messages.create!(creator: @other_one, body: "Tu passes au verger ce midi ?")
    @sent = @conv.ping_messages.create!(creator: @me, body: "Oui, vers 12 h 30 — je prends le pain.")
    @thanks  = @conv.ping_messages.create!(creator: @other_one, body: "Parfait, à tout à l'heure 🌿")
  end

  def open_panel
    page.execute_script("document.querySelector('[data-testid=notifications-sidebar]').hidden=false")
    assert_selector "[data-testid=notifications-sidebar]", visible: true, wait: 5
  end

  def capture(name)
    dir = Rails.root.join("tmp", "captures-1037")
    FileUtils.mkdir_p(dir)
    page.save_screenshot(dir.join("#{name}.png").to_s)
  end

  # Ce que le navigateur peint vraiment, pour une ligne donnée.
  MEASURE_JS = <<~JS.freeze
    (() => {
      const panneau = document.querySelector("[data-testid=notifications-sidebar]")
      const lignes = [...document.querySelectorAll("[data-testid=sidebar-ping-message]")]
      const p = panneau.getBoundingClientRect()
      return {
        fondPanneau: getComputedStyle(panneau).backgroundColor,
        largeurPanneau: Math.round(p.width),
        deborde: document.documentElement.scrollWidth > document.documentElement.clientWidth + 1,
        scrollX: window.scrollX,
        lignes: lignes.map(l => {
          const bulle = l.querySelector("[data-testid=sidebar-ping-bubble]")
          const b = bulle.getBoundingClientRect()
          const s = getComputedStyle(bulle)
          return {
            mien: l.hasAttribute("data-mine"),
            direction: getComputedStyle(l).flexDirection,
            fond: s.backgroundColor,
            ombre: s.boxShadow,
            // Marge laissée à gauche et à droite de la bulle DANS le panneau :
            // c'est le blanc laissé en face qui dit de quel côté on est.
            gauche: Math.round(b.left - p.left),
            droite: Math.round(p.right - b.right),
            largeur: Math.round(b.width),
            auteur: [...l.querySelectorAll(".tn-ping-author, .tn-ping-author-me")]
                      .filter(e => getComputedStyle(e).display !== "none")
                      .map(e => e.textContent.trim())
          }
        })
      }
    })()
  JS

  test "le lanceur porte « Il y a du nouveau » quand il y a du nouveau" do
    project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @me)
    board = project.install_tool!(kind: "message_board", name: "Annonces", creator: @me).root_recording
    rec = Recording.compose!(bucket: project, creator: @other_one, parent: board,
                             recordable: Message.new, title: "Point météo")
    Notification.create!(recipient: @me, actor: @other_one, recording: rec, kind: "comment")

    sign_in_as @me
    # Le libellé est celui de la pastille de l'en-tête du haut, qui ne vit plus
    # que sous la largeur `lg` (au-delà, le cadre range le lanceur dans sa
    # barre) et le porte en entier à partir de `sm` : une tablette.
    on_mobile(largeur: 800, hauteur: 1000) do
      visit root_path(ancienne: 1)
      assert_selector "[data-testid=notif-launcher]", wait: 5
      capture("lanceur-nouveau")

      assert_equal "Il y a du nouveau", find("[data-testid=notif-launcher]").text.strip
      assert_selector "[data-testid=notif-launcher-dot]"
    end
  end

  # ISC-902 — ce que le blanc aurait pu casser : la section « Nouveautés » et la
  # ligne non lue qu'elle porte. Deux fonds égaux = un non-lu qui ne se voit plus.
  test "une notification non lue se détache encore de sa section" do
    project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @me)
    board = project.install_tool!(kind: "message_board", name: "Annonces", creator: @me).root_recording
    rec = Recording.compose!(bucket: project, creator: @other_one, parent: board,
                             recordable: Message.new, title: "Point météo")
    Notification.create!(recipient: @me, actor: @other_one, recording: rec, kind: "comment")

    sign_in_as @me
    visit root_path(ancienne: 1)
    open_panel
    assert_selector "[data-testid=notif-item]", wait: SERVER_WAIT
    capture("panneau-non-lu")

    backgrounds = page.evaluate_script(<<~JS)
      (() => {
        const section = document.querySelector("[data-testid=notif-section-new-for-you]")
        const item = section.querySelector("[data-testid=notif-item]")
        return {
          section: getComputedStyle(section).backgroundColor,
          item: getComputedStyle(item).backgroundColor,
          panneau: getComputedStyle(document.querySelector("[data-testid=notifications-sidebar]")).backgroundColor
        }
      })()
    JS
    puts "\n  section « Nouveautés » : #{backgrounds['section']} · ligne non lue : #{backgrounds['item']} · panneau : #{backgrounds['panneau']}"

    assert_equal "rgb(255, 255, 255)", backgrounds["panneau"]
    assert_equal "rgb(253, 248, 238)", backgrounds["section"], "humus-50 PLEIN, et non plus à 40 %"
    assert_equal "rgb(255, 255, 255)", backgrounds["item"], "la ligne non lue reste blanche…"
    assert_not_equal backgrounds["section"], backgrounds["item"], "…et se détache donc de sa section"
  end
end
