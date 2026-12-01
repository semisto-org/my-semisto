require "application_system_test_case"

# #874 — l'ajout de PLUSIEURS personnes à un groupe, au navigateur. Ce que
# l'intégration ne peut pas prouver : que le sélecteur filtre à la frappe, qu'on
# choisit au clavier ET à la souris, que chaque choix devient un jeton, et que le
# lot part vraiment quand on soumet.
class HubSettingsGroupsSystemTest < ApplicationSystemTestCase
  setup do
    @admin = users(:one)
    @hub = @admin.memberships.order(:created_at, :id).first.hub
    @admin.memberships.where.not(hub_id: @hub.id).delete_all
    Membership.find_or_create_by!(user: @admin, hub: @hub).update!(role: "admin")
    @admin.update!(full_name: "Michael Brasseur")

    @gens = [ "Maïlys Vanloo", "Mohammad Weberling", "Nadia Nouvelle", "Octave Ortie" ].each_with_index.map do |nom, i|
      u = User.create!(email_address: "p#{i}-874@terranova.test", password: "password-874-1234", full_name: nom)
      Membership.create!(user: u, hub: @hub, role: "member")
      u
    end
    @groupe = @hub.groups.create!(name: "Cercle Design")
  end

  def champ = "[data-testid='group-people-#{@groupe.id}-input']"
  def liste = "[data-testid='group-people-#{@groupe.id}-list']"

  test "on choisit deux personnes — une au clavier, une à la souris — et le lot part" do
    sign_in_as @admin
    visit hub_settings_groups_path
    assert_selector "[data-testid='group-card-#{@groupe.id}']"
    screenshot_fullpage("874-groupes-liste")

    # Le secours sans JS est masqué UNE FOIS le contrôleur connecté — et
    # neutralisé, pour que le lot ne parte pas avec des ids fantômes.
    assert_no_selector "[data-testid='group-people-#{@groupe.id}-fallback']", visible: true

    # ── Au clavier : filtrer, ↓, Entrée ──
    find(champ).click
    find(champ).send_keys("mailys") # sans accent : le filtre est insensible aux accents
    assert_selector "#{liste} [role=option]", count: 1
    find(champ).send_keys(:arrow_down, :enter)
    assert_selector "[data-testid='group-card-#{@groupe.id}'] [data-token]", count: 1

    # ── À la souris : filtrer, cliquer l'option ──
    find(champ).send_keys("Mohammad")
    assert_selector "#{liste} [role=option]", count: 1
    find("#{liste} [role=option]").click
    assert_selector "[data-testid='group-card-#{@groupe.id}'] [data-token]", count: 2
    screenshot_fullpage("874-ajout-multiple-jetons")

    # Aucun débordement horizontal du document, à la largeur du panneau.
    assert_equal 0, page.evaluate_script("window.scrollX")
    assert page.evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth + 1"),
           "l'écran ne déborde pas horizontalement"

    # ── Le lot part ──
    js_click "[data-testid='group-add-submit-#{@groupe.id}']"
    assert_selector "[data-testid='group-card-#{@groupe.id}']", wait: ATTENTE_SERVEUR
    noms = @groupe.reload.users.map(&:full_name).sort
    assert_equal [ "Maïlys Vanloo", "Mohammad Weberling" ], noms
  end

  test "le sélecteur ne propose pas d'inviter une adresse inconnue" do
    sign_in_as @admin
    visit hub_settings_groups_path
    find(champ).click
    find(champ).send_keys("inconnu@exemple.org")
    # Rien à choisir : un groupe ne contient que des membres du hub.
    assert_selector "#{liste} [role=option]", count: 0
  end

  test "renommer un groupe depuis l'écran, sans perdre ses membres" do
    @groupe.users << @gens.first
    sign_in_as @admin
    visit hub_settings_groups_path

    js_fill "group-name-#{@groupe.id}", "Cercle Conception"
    js_submit "[data-testid='group-rename-#{@groupe.id}']"
    # On attend le NOUVEAU NOM, pas la carte : la carte existe DÉJÀ avant le
    # renommage, si bien que l'attente passait instantanément et que le `reload`
    # qui suit lisait la base avant que l'écriture ait atterri. Sous charge, la
    # fenêtre s'élargit et le test rougit (relevé au banc du 2026-08-27, vert aux
    # trois bancs précédents — le profil de #919).
    # Le nom vit dans la VALEUR du champ de renommage ; ce que la carte AFFICHE,
    # c est la poignée dérivée du nom. C est elle le signal neuf : elle valait
    # « @cercle-design » avant, elle vaut « @cercle-conception » après.
    assert_selector "[data-testid='group-card-#{@groupe.id}']", text: "@cercle-conception", wait: 10

    @groupe.reload
    assert_equal "Cercle Conception", @groupe.name
    assert_equal 1, @groupe.users.count
    screenshot_fullpage("874-renommage")
  end
end
