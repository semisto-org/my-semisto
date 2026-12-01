require "application_system_test_case"

# #892 — la fonction d'impersonation était construite mais inatteignable. Ce
# banc photographie le parcours qui manquait : la PORTE (menu de saut), le
# JOURNAL, et le BANDEAU de sortie pendant une session.
class NetworkDoorTest < ApplicationSystemTestCase
  setup do
    @hub = hubs(:wallonie)
    @superadmin = users(:one)
    @superadmin.update!(superadmin: true, full_name: "Michael Brasseur")
    @cible = users(:two)
    @cible.update!(full_name: "Louis Berger")
    Membership.find_or_create_by!(user: @cible, hub: @hub) { |m| m.role = "admin" }.update!(role: "admin")
  end

  test "la porte, le journal et le bandeau" do
    sign_in_as @superadmin
    visit root_path

    # ── La porte, en DEUX pièces depuis #888 ──────────────────────────────
    #
    # « Réseau » s'ouvre depuis Adminland (2026-10-28, il a quitté la barre du
    # cadre) ; le lien direct vers le journal, lui, est resté dans le menu de saut.
    assert_no_selector "[data-testid=cadre] [data-testid=cadre-network]"

    ouvrir_le_saut!
    assert_selector "[data-testid=jump-impersonations]"
    screenshot_responsive("impersonation-01-porte")

    # ── Le journal. ───────────────────────────────────────────────────────
    visit network_impersonations_path
    assert_text I18n.t("network.impersonation.title")
    screenshot_responsive("impersonation-02-journal")

    # ── Le bandeau, pendant une session. ──────────────────────────────────
    #
    # On assert sur le BANDEAU et sur le bouton de sortie, jamais sur le nom de
    # la cible : ce nom figure DÉJÀ dans le journal, si bien qu'un clic qui
    # n'aurait pas abouti aurait laissé le test vert sur l'écran précédent.
    # (C'est ce qui est arrivé à la première écriture de ce test — les captures
    # 02 et 03 étaient identiques au bit près.)
    #
    # #1241 — il faut CHERCHER avant d'avoir un bouton : la liste plate des
    # admins n'existe plus, l'écran nu ne propose personne.
    js_fill "q", "Berger"
    js_submit "[data-testid=impersonation-search-submit]"
    assert_selector "[data-testid=impersonation-enter]", minimum: 1
    first("[data-testid=impersonation-enter]").click
    # Filet de SOUMISSION : le clic synthétique sur un `button_to` se perd sous
    # selenium (même cause que le filet de révélation des menus •••, #696). On
    # soumet alors le formulaire directement. Le filet ne peut pas masquer un
    # échec : l'assertion qui suit exige le BANDEAU, pas l'écran de départ.
    #
    # #1350 — le filet REFAIT SA CAPTURE. Le bouton était trouvé avant le clic,
    # puis réutilisé après une attente de vingt secondes : c'est la plus longue
    # fenêtre de péremption du banc, et un seul geste part sous l'enveloppe.
    unless has_selector?("[data-testid=impersonation-banner]", wait: ATTENTE_SERVEUR)
      sur_le_noeud_vivant!("filet de soumission — entrer dans la peau") do
        page.execute_script("arguments[0].closest('form').requestSubmit()",
                            first("[data-testid=impersonation-enter]"))
      end
    end

    assert_selector "[data-testid=impersonation-banner]", wait: 10
    within "[data-testid=impersonation-banner]" do
      assert_selector "[data-testid=impersonation-quit]"
    end
    screenshot_responsive("impersonation-03-bandeau")

    # Et la sortie ramène bien le superadmin chez lui — même filet de soumission.
    find("[data-testid=impersonation-quit]").click
    if has_selector?("[data-testid=impersonation-banner]", wait: ATTENTE_SERVEUR)
      sur_le_noeud_vivant!("filet de soumission — quitter la peau") do
        page.execute_script("arguments[0].closest('form').requestSubmit()",
                            find("[data-testid=impersonation-quit]"))
      end
    end
    assert_no_selector "[data-testid=impersonation-banner]", wait: 10

    # Et on est VRAIMENT ressorti, pas seulement sur un rendu sans bandeau : on
    # recharge et le bandeau reste absent.
    #
    # Ce qu'on n'assert PAS : sur quel écran on atterrit. `stop_impersonation!`
    # remet `session[:hub_id]` à nil — le superadmin repart de la sélection de
    # hub, DÉLIBÉRÉMENT. Une assertion sur le menu de saut mesurait donc l'écran
    # d'arrivée, qui n'est pas le sujet, et passait par chance selon la
    # redirection. (Elle a rougi une fois sur deux au banc du 2026-08-27.)
    visit root_path
    assert_no_selector "[data-testid=impersonation-banner]", wait: 10
  end

  private

  def ouvrir_le_saut!
    # Sur grand écran, le menu de saut s'ouvre depuis « Rechercher », en tête
    # de la barre du cadre (l'en-tête du haut y est replié).
    find("[data-testid=cadre-recherche]").click
    unless has_selector?("[data-jump-menu-target=panel]:not([hidden])", wait: ATTENTE_SERVEUR)
      # Filet de révélation (#696) : depuis le mouvement de menus
      # (docs/design-motion.md partie II), .tn-menu part opacity:0 au repos —
      # .is-open est requis en plus de `hidden` pour que le panneau soit visible.
      # 2026-10-28 : le panneau est un <dialog> modal — on repasse par le
      # contrôleur (`jump-menu:open` n'ouvre que l'exemplaire visible).
      page.execute_script("document.dispatchEvent(new CustomEvent('jump-menu:open'))")
    end
  end
end
