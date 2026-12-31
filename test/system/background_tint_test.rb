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
    @other_one = users(:two)
    @hub = @michael.memberships.order(:created_at, :id).first.hub
    @michael.update!(full_name: "Michael Brasseur", background_tint: nil)
    @other_one.update!(full_name: "Nadia Ben Ali", background_tint: nil)
    Membership.find_or_create_by!(user: @other_one, hub: @hub) { |m| m.role = "member" }
    [ @michael, @other_one ].each { |u| u.memberships.where.not(hub_id: @hub.id).delete_all }
  end

  def screenshot(name)
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    page.save_screenshot(dir.join("#{name}.png").to_s)
  end

  def body_background = page.evaluate_script("getComputedStyle(document.body).backgroundColor")

  # Le fond change après un aller-retour serveur. On SONDE, on ne dort pas — et
  # le seuil d'abandon est celui du banc (#919 : 5 s en dur faisait rougir des
  # tests parfaitement justes sous trois workers).
  def wait_for_background(expected, timeout: SERVER_WAIT)
    limit = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
    sleep 0.05 while body_background != expected &&
                     Process.clock_gettime(Process::CLOCK_MONOTONIC) < limit
    assert_equal expected, body_background
  end

  def rgb_of(key)
    r, g, b = User::BACKGROUND_TINTS.fetch(key).delete_prefix("#").scan(/../).map { |c| c.to_i(16) }
    "rgb(#{r}, #{g}, #{b})"
  end

  test "cliquer une pastille change le fond, et le retour au défaut le rend" do
    sign_in_as @michael
    visit projects_path(ancienne: 1)

    default = body_background
    screenshot("894-avant-fond-par-defaut")

    find("[data-testid=tint-toggle]").click
    assert_selector "[data-testid=tint-swatch-mousse]", wait: SERVER_WAIT
    screenshot("894-la-goutte-ouverte")

    find("[data-testid=tint-swatch-mousse]").click
    # Le fond change après un aller-retour serveur : on ATTEND la valeur plutôt
    # que de la lire tout de suite — sinon le test mesure la page d'avant.
    wait_for_background rgb_of("mousse")
    assert_equal "mousse", @michael.reload.background_tint
    screenshot("894-michael-mousse")

    # Le retour au défaut — une teinte qu'on ne peut pas annuler est un piège.
    find("[data-testid=tint-toggle]").click
    find("[data-testid=tint-reset]").click
    wait_for_background default
    assert_nil @michael.reload.background_tint
  end

  test "deux comptes du même hub, deux fonds" do
    @michael.update!(background_tint: "prune")
    @other_one.update!(background_tint: "lin")

    sign_in_as @michael
    visit projects_path(ancienne: 1)
    assert_equal rgb_of("prune"), body_background
    screenshot("894-compte-michael-prune")

    sign_in_as @other_one
    visit projects_path(ancienne: 1)
    assert_equal rgb_of("lin"), body_background
    screenshot("894-compte-nadia-lin")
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
    wait_for_background rgb_of("argile")

    card_after = page.evaluate_script(
      "getComputedStyle(document.querySelector('[data-testid=project-card-#{project.id}] a')).backgroundColor")
    assert_equal card_before, card_after, "la teinte a débordé sur la carte"
  end
end
