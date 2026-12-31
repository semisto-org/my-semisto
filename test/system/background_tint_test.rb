require "application_system_test_case"

# #894 — la teinte de fond, AU NAVIGATEUR.
#
# Deux choses ne se prouvent qu'ici : que la goutte s'ouvre et que cliquer une
# pastille change le fond SOUS LES YEUX, et que deux comptes du même hub voient
# chacun le sien. C'est aussi ce banc qui produit les deux captures demandées par
# la Definition of Done.
class BackgroundTintSystemTest < ApplicationSystemTestCase
  setup do
    @michael = users(:one)
    @autre = users(:two)
    @hub = @michael.memberships.order(:created_at, :id).first.hub
    @michael.update!(full_name: "Michael Brasseur", background_tint: nil)
    @autre.update!(full_name: "Nadia Ben Ali", background_tint: nil)
    Membership.find_or_create_by!(user: @autre, hub: @hub) { |m| m.role = "member" }
    [ @michael, @autre ].each { |u| u.memberships.where.not(hub_id: @hub.id).delete_all }
  end

  def capture_ecran(name)
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    page.save_screenshot(dir.join("#{name}.png").to_s)
  end

  def fond_du_body = page.evaluate_script("getComputedStyle(document.body).backgroundColor")

  # Le fond change après un aller-retour serveur. On SONDE, on ne dort pas — et
  # le seuil d'abandon est celui du banc (#919 : 5 s en dur faisait rougir des
  # tests parfaitement justes sous trois workers).
  def attendre_le_fond(expected, timeout: ATTENTE_SERVEUR)
    limit = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
    sleep 0.05 while fond_du_body != expected &&
                     Process.clock_gettime(Process::CLOCK_MONOTONIC) < limit
    assert_equal expected, fond_du_body
  end

  def rgb_de(key)
    r, g, b = User::BACKGROUND_TINTS.fetch(key).delete_prefix("#").scan(/../).map { |c| c.to_i(16) }
    "rgb(#{r}, #{g}, #{b})"
  end

  test "cliquer une pastille change le fond, et le retour au défaut le rend" do
    sign_in_as @michael
    visit projects_path(ancienne: 1)

    default = fond_du_body
    capture_ecran("894-avant-fond-par-defaut")

    find("[data-testid=tint-toggle]").click
    assert_selector "[data-testid=tint-swatch-mousse]", wait: ATTENTE_SERVEUR
    capture_ecran("894-la-goutte-ouverte")

    find("[data-testid=tint-swatch-mousse]").click
    # Le fond change après un aller-retour serveur : on ATTEND la valeur plutôt
    # que de la lire tout de suite — sinon le test mesure la page d'avant.
    attendre_le_fond rgb_de("mousse")
    assert_equal "mousse", @michael.reload.background_tint
    capture_ecran("894-michael-mousse")

    # Le retour au défaut — une teinte qu'on ne peut pas annuler est un piège.
    find("[data-testid=tint-toggle]").click
    find("[data-testid=tint-reset]").click
    attendre_le_fond default
    assert_nil @michael.reload.background_tint
  end

  test "deux comptes du même hub, deux fonds" do
    @michael.update!(background_tint: "prune")
    @autre.update!(background_tint: "lin")

    sign_in_as @michael
    visit projects_path(ancienne: 1)
    assert_equal rgb_de("prune"), fond_du_body
    capture_ecran("894-compte-michael-prune")

    sign_in_as @autre
    visit projects_path(ancienne: 1)
    assert_equal rgb_de("lin"), fond_du_body
    capture_ecran("894-compte-nadia-lin")
  end

  # Le périmètre, mesuré plutôt que déclaré : le fond du body change, celui des
  # cartes ne change pas. C'est ce que Michael pose pour cette première étape.
  test "la teinte s'arrête au body — les cartes restent blanches" do
    project = @hub.projects.create!(name: "Verger d'Yvoir", kind: "circle",
                                   creator: @michael, access: "all_access")
    project.project_memberships.find_or_create_by!(user: @michael)

    sign_in_as @michael
    visit projects_path(ancienne: 1)
    card_before = page.evaluate_script(
      "getComputedStyle(document.querySelector('[data-testid=project-card-#{project.id}] a')).backgroundColor")

    find("[data-testid=tint-toggle]").click
    find("[data-testid=tint-swatch-argile]").click
    attendre_le_fond rgb_de("argile")

    card_after = page.evaluate_script(
      "getComputedStyle(document.querySelector('[data-testid=project-card-#{project.id}] a')).backgroundColor")
    assert_equal card_before, card_after, "la teinte a débordé sur la carte"
  end
end
