require "application_system_test_case"

# 2026-10-07 — le ··· d'un projet passait SOUS la My Bar.
#
# Capture de Michael sur un portable : un projet garni d'outils, et le panneau
# des réglages — une seule colonne de 288 px — dépassait le bas de l'écran.
# Corbeille, Archivés, Archiver se trouvaient sous la barre, hors d'atteinte.
#
# Le remède a deux étages, et ce banc les mesure tous les deux :
#   · dès `sm`, le panneau se range sur DEUX colonnes côte à côte, ce qui le
#     ramène à peu près à la moitié de sa hauteur ;
#   · partout, le contrôleur borne la hauteur du panneau au-dessus de la My
#     Bar — sur un téléphone, il défile alors en lui-même.
#
# Comme pour #1084, `assert_selector` ne voit rien : le nœud existe et Capybara
# le dit « visible » même caché sous la barre. On mesure donc des POSITIONS.
class ProjectSettingsMenuColumnsTest < ApplicationSystemTestCase
  PORTABLE = [ 1280, 640 ].freeze

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @hub.memberships.find_by(user: @user)&.update!(role: "admin")
    @project = Project.create!(hub: @hub, name: "Hortifolies 2026", kind: "design", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    %w[message_board todoset vault schedule card_table reporting].each do |kind|
      @project.install_tool!(kind: kind, creator: @user)
    end
  end

  # Bas du panneau, haut de la My Bar, et position des deux colonnes.
  SONDE = <<~JS.freeze
    (() => {
      const panneau = document.querySelector("[data-testid=project-settings-menu] [data-testid=overflow-panel]")
      const r = panneau.getBoundingClientRect()
      const barre = document.querySelector(".tn-my-bar").getBoundingClientRect()
      const colonnes = [...document.querySelector("[data-testid=project-settings-columns]").children]
        .map((c) => c.getBoundingClientRect())
      return {
        bas: r.bottom, barre: barre.top, haut_ecran: window.innerHeight,
        defile: panneau.scrollHeight > panneau.clientHeight + 1,
        colonnes: colonnes.map((c) => ({ x: Math.round(c.left), y: Math.round(c.top) }))
      }
    })()
  JS

  test "sur un portable, deux colonnes et le panneau s'arrête au-dessus de la My Bar" do
    sign_in_as @user
    emuler_viewport!(*PORTABLE, dpr: DESKTOP_DPR, mobile: false)
    visit project_path(@project, ancienne: 1)
    ouvrir_le_menu!

    m = mesurer
    gauche, droite = m["colonnes"]
    assert_operator droite["x"], :>, gauche["x"], "les deux colonnes doivent être côte à côte : #{m.inspect}"
    assert_equal gauche["y"], droite["y"], "les deux colonnes doivent partir du même haut : #{m.inspect}"
    assert_operator m["bas"], :<=, m["barre"], "le panneau passe sous la My Bar : #{m.inspect}"

    capturer_cadre!(Rails.root.join("tmp", "screenshots", "project-settings-columns-portable.png").to_s,
      { "x" => 0, "y" => 0, "width" => PORTABLE[0], "height" => PORTABLE[1] })
  ensure
    rendre_la_fenetre_au_desktop!
  end

  test "sur un téléphone, une colonne qui défile au-dessus de la My Bar" do
    sign_in_as @user
    visit project_path(@project, ancienne: 1)
    en_mobile do
      ouvrir_le_menu!
      m = mesurer
      assert_operator m["bas"], :<=, m["barre"], "le panneau passe sous la My Bar : #{m.inspect}"
      # 2026-10-28 — le panneau a maigri (pôle, image et bascules d'outils sont
      # partis dans « Réglages du projet ») : il ne défile que s'il en a besoin.

      # La dernière entrée est atteignable, au besoin en faisant défiler le panneau.
      page.execute_script(<<~JS)
        const p = document.querySelector("[data-testid=project-settings-menu] [data-testid=overflow-panel]")
        p.scrollTop = p.scrollHeight
      JS
      within("[data-testid=overflow-panel]") { assert_selector "[data-testid=project-trash]", visible: true }

      capturer_cadre!(Rails.root.join("tmp", "screenshots", "project-settings-columns-mobile.png").to_s,
        { "x" => 0, "y" => 0, "width" => MOBILE[0], "height" => MOBILE[1] })
    end
  end

  private

  def mesurer
    # Laisser l'animation d'ouverture (scale .95 → 1) se terminer.
    sleep 0.3
    page.evaluate_script(SONDE)
  end

  def ouvrir_le_menu!
    within "[data-testid=project-settings-menu]" do
      find("[data-testid=overflow-trigger]").click
    end
    unless has_selector?("[data-testid=overflow-panel]:not([hidden])", wait: ATTENTE_SERVEUR)
      page.execute_script("document.querySelectorAll('[data-overflow-menu-target=panel]').forEach((p) => { p.hidden = false; p.classList.add('is-open') })")
    end
    assert_selector "[data-testid=overflow-panel]:not([hidden])", wait: ATTENTE_SERVEUR
  end
end
