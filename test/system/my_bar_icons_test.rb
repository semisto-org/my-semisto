require "application_system_test_case"

# #741 — la barre en icônes, VUE au navigateur aux deux largeurs. Le contrat DOM
# est couvert par l'intégration ; ici on vérifie que chaque accès est bel et bien
# CLIQUABLE à 1440 comme à 390 — c'est tout l'objet du changement pour les trois
# accès simples, qui n'existaient pas du tout sur téléphone.
class MyBarIconsTest < ApplicationSystemTestCase
  # Mis à jour au tour du 2026-08-21 : Timesheets a quitté les LIENS pour devenir
  # un panneau (#770), et Pings a quitté les LIENS sans devenir un panneau — c'est
  # un OUVREUR de la barre latérale, donc un `<button>` (#771). L'écran `/pings`
  # n'existe plus : chercher `my-bar-link-pings` ici, c'était chercher une page
  # retirée par décision. La barre compte désormais HUIT accès, pas sept, et les
  # trois natures passent le même examen d'atteignabilité — c'est bien l'objet
  # de ce banc : présent ne veut pas dire cliquable sur une barre qui surplombe.
  ACCES    = %w[tasks events bookmarks my-activity notes timesheets].freeze
  # 2026-10-08 — « Brouillons » a quitté la barre : il vit dans le menu avatar.
  OUVREURS = %w[my-bar-pings].freeze

  setup do
    @user = users(:one)
    sign_in_as @user
  end

  # Un élément est ATTEIGNABLE si c'est bien lui qui reçoit les clics au centre
  # de sa propre boîte — la My Bar est fixe et se superpose à la page, donc un
  # accès « présent » peut très bien être recouvert.
  def atteignable?(selector)
    page.evaluate_script(<<~JS, find(selector))
      ((node) => {
        const r = node.getBoundingClientRect()
        if (r.width === 0 || r.height === 0) return false
        const top = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2)
        return top === node || node.contains(top) || (top && top.contains(node))
      })(arguments[0])
    JS
  end

  def tous_les_acces
    ACCES.map { |k| "[data-testid=tray-toggle-#{k}]" } +
      OUVREURS.map { |k| "[data-testid=#{k}]" }
  end

  test "les sept accès sont des icônes atteignables sur DESKTOP" do
    page.driver.browser.manage.window.resize_to(*DESKTOP)
    visit root_path(ancienne: 1)
    tous_les_acces.each do |sel|
      assert_selector sel
      assert atteignable?(sel), "#{sel} n'est pas cliquable à #{DESKTOP.first} px"
    end
    screenshot_responsive("741-my-bar")
  end

  test "les sept accès sont des icônes atteignables sur MOBILE (390 px)" do
    page.driver.browser.manage.window.resize_to(390, 844)
    visit root_path(ancienne: 1)
    tous_les_acces.each do |sel|
      assert_selector sel
      assert atteignable?(sel), "#{sel} n'est pas cliquable à 390 px"
    end
    page.driver.browser.manage.window.resize_to(*DESKTOP)
  end
end
