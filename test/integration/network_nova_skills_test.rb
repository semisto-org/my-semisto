require "test_helper"

# ISC-621 (#778) — l'écran GLOBAL des savoirs de Nova, dans `/network`.
#
# Deux choses à prouver, et elles ne sont pas de même nature :
#   • la PORTÉE — ce qu'on écrit ici a bien `hub_id` NULL et arrive dans
#     `NovaSkills.load` de DEUX hubs différents. C'est le cœur de l'issue : le
#     régime global était câblé au modèle et inatteignable par l'application ;
#   • l'ISOLATION DANS LES DEUX SENS — cet écran ne montre ni n'édite rien qui
#     appartienne à un hub, et il ne peut pas fabriquer une ligne de hub. Un
#     écran « global » qui laisserait passer un `hub_id` serait une fuite.
class NetworkNovaSkillsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
  end

  def connecter_superadmin
    @user.update!(superadmin: true)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def connecter_admin_de_hub
    sign_in_as @user # admin de Wallonie, mais PAS superadmin
    post switch_hub_path(@hub)
  end

  # --- La garde (héritée d'InterfaceController, jamais recopiée) --------------

  test "un non-superadmin est refusé sur GET, POST, PATCH et DELETE" do
    global = NovaSkill.create!(hub: nil, title: "Comment fonctionne Terranova", body: "<p>Un savoir.</p>")
    repo = NovaSkillRepo.create!(hub: nil, repo_url: "https://github.com/semisto/nova-skills")
    connecter_admin_de_hub

    get network_nova_skills_path
    assert_redirected_to root_path

    get new_network_nova_skill_path
    assert_redirected_to root_path

    get edit_network_nova_skill_path(global)
    assert_redirected_to root_path

    assert_no_difference -> { NovaSkill.count } do
      post network_nova_skills_path, params: { nova_skill: { title: "Pirate", body: "<p>x</p>" } }
    end
    assert_redirected_to root_path

    patch network_nova_skill_path(global), params: { nova_skill: { title: "Détourné" } }
    assert_redirected_to root_path
    assert_equal "Comment fonctionne Terranova", global.reload.title

    assert_no_difference -> { NovaSkill.count } do
      delete network_nova_skill_path(global)
    end
    assert_redirected_to root_path

    assert_no_difference -> { NovaSkillRepo.count } do
      post network_nova_skill_repos_path, params: { nova_skill_repo: { repo_url: "https://github.com/pirate/x" } }
      delete network_nova_skill_repo_path(repo)
    end
    assert_redirected_to root_path
  end

  # --- Les savoirs globaux ---------------------------------------------------

  test "l'écran liste les savoirs globaux, avec leur état et leur dernière modification" do
    NovaSkill.create!(hub: nil, title: "Comment fonctionne Terranova", usage: "Toujours", body: "<p>Un savoir.</p>")
    NovaSkill.create!(hub: nil, title: "Savoir en pause", enabled: false, body: "<p>Repos.</p>")
    connecter_superadmin

    get network_nova_skills_path
    assert_response :success
    assert_select "[data-testid=network-nova-skill]", count: 2
    assert_select "[data-testid=network-nova-skills-list]", text: /Comment fonctionne Terranova/
    etats = css_select("[data-testid=network-nova-skill-state]").map { |n| n.text.strip }
    assert_includes etats, "Actif"
    assert_includes etats, "Désactivé"
  end

  test "un savoir créé ici est global, et Nova l'emporte dans DEUX hubs différents" do
    connecter_superadmin

    assert_difference -> { NovaSkill.count }, 1 do
      post network_nova_skills_path, params: { nova_skill: {
        title: "Comment fonctionne Terranova", usage: "Pour se repérer", enabled: "1",
        body: "<p>Tout est un Recording.</p>"
      } }
    end
    assert_redirected_to network_nova_skills_path

    skill = NovaSkill.order(:created_at).last
    assert_nil skill.hub_id, "un savoir créé sur l'écran réseau est GLOBAL"
    assert_equal NovaSkill::SAVOIR, skill.kind

    # La preuve qui vaut : le même savoir arrive dans le catalogue des DEUX hubs.
    [ @hub, @autre_hub ].each do |hub|
      assert_includes NovaSkills.load(hub), "Comment fonctionne Terranova",
                      "le savoir global doit partir avec Nova dans #{hub.name}"
    end
  end

  test "un savoir global s'édite, se désactive et se retire" do
    skill = NovaSkill.create!(hub: nil, title: "Brouillon", body: "<p>Version 1.</p>")
    connecter_superadmin

    get edit_network_nova_skill_path(skill)
    assert_response :success

    patch network_nova_skill_path(skill), params: { nova_skill: { title: "Version corrigée", enabled: "0" } }
    assert_redirected_to network_nova_skills_path
    skill.reload
    assert_equal "Version corrigée", skill.title
    assert_not skill.enabled
    assert_nil skill.hub_id, "corriger un savoir global ne lui pose pas de hub"

    assert_difference -> { NovaSkill.count }, -1 do
      delete network_nova_skill_path(skill)
    end
  end

  test "un titre vide est refusé, et l'écran le dit" do
    connecter_superadmin
    post network_nova_skills_path, params: { nova_skill: { title: "", body: "<p>x</p>" } }
    assert_response :unprocessable_content
    assert_select "[data-testid=network-nova-skill-errors]"
  end

  # --- L'isolation, dans le sens hub → réseau --------------------------------

  test "l'écran réseau ne montre ni n'édite le savoir d'un hub" do
    du_hub = NovaSkill.create!(hub: @hub, title: "Tarifs de la pépinière", body: "<p>12 €.</p>")
    connecter_superadmin

    get network_nova_skills_path
    assert_response :success
    assert_select "[data-testid=network-nova-skills-list]", text: /Tarifs de la pépinière/, count: 0

    get edit_network_nova_skill_path(du_hub)
    assert_response :not_found

    patch network_nova_skill_path(du_hub), params: { nova_skill: { title: "Détourné" } }
    assert_response :not_found

    delete network_nova_skill_path(du_hub)
    assert_response :not_found
    assert_equal "Tarifs de la pépinière", du_hub.reload.title
  end

  test "un hub_id glissé dans les paramètres ne fabrique pas une ligne de hub" do
    connecter_superadmin
    post network_nova_skills_path, params: { nova_skill: {
      title: "Tentative", body: "<p>x</p>", hub_id: @hub.id, kind: NovaSkill::MINUTES_TEMPLATE
    } }
    skill = NovaSkill.find_by!(title: "Tentative")
    assert_nil skill.hub_id, "hub_id ne se lit jamais des paramètres sur l'écran réseau"
    assert_equal NovaSkill::SAVOIR, skill.kind, "cet écran n'écrit que des savoirs"
  end

  # --- Les dépôts GitHub globaux (le trou que l'issue bouche) ----------------

  test "un dépôt global s'ajoute et se retire depuis la page des savoirs" do
    connecter_superadmin

    assert_difference -> { NovaSkillRepo.count }, 1 do
      post network_nova_skill_repos_path, params: { nova_skill_repo: {
        repo_url: "https://github.com/semisto/nova-skills", access_token: "ghp_secret"
      } }
    end
    assert_redirected_to network_nova_skills_path

    repo = NovaSkillRepo.order(:created_at).last
    assert_nil repo.hub_id, "un dépôt ajouté sur l'écran réseau est GLOBAL"
    assert repo.enabled
    assert_equal "ghp_secret", repo.access_token

    # Le critère de l'issue, prouvé SUR L'ÉCRAN DE HUB lui-même — dont pas une
    # ligne n'a bougé : le dépôt apparaît dans « 🌍 Globaux réseau » des deux
    # hubs, parce que c'est `NovaSkillRepo` qui l'y met.
    [ @hub, @autre_hub ].each do |hub|
      assert_includes NovaSkillRepo.for_hub(hub), repo
      post switch_hub_path(hub)
      get hub_settings_nova_skill_repos_path
      assert_response :success
      assert_select "body", text: /https:\/\/github\.com\/semisto\/nova-skills/,
                    message: "le dépôt global doit se lire sur l'écran de #{hub.name}"
    end
    post switch_hub_path(@hub)

    get network_nova_skills_path
    assert_select "[data-testid=network-nova-repo]", count: 1

    assert_difference -> { NovaSkillRepo.count }, -1 do
      delete network_nova_skill_repo_path(repo)
    end
  end

  test "un dépôt sans URL est refusé sans planter" do
    connecter_superadmin
    assert_no_difference -> { NovaSkillRepo.count } do
      post network_nova_skill_repos_path, params: { nova_skill_repo: { repo_url: "" } }
    end
    assert_redirected_to network_nova_skills_path
    assert flash[:alert].present?
  end

  test "le dépôt d'un hub ne se retire pas depuis l'écran réseau" do
    du_hub = NovaSkillRepo.create!(hub: @hub, repo_url: "https://github.com/wallonie/skills")
    connecter_superadmin
    delete network_nova_skill_repo_path(du_hub)
    assert_response :not_found
    assert NovaSkillRepo.exists?(du_hub.id)
  end

  # --- L'entrée depuis l'accueil de /network ---------------------------------

  # v2 : /network atterrit sur l'écran React du réseau, qui porte le lien vers
  # les savoirs (`network-nova-skills-link`, gelé dans `pages/network/Reseau.test.tsx`).
  test "l'accueil de /network mène à l'écran du réseau, qui porte l'entrée des savoirs" do
    connecter_superadmin
    get network_root_path
    assert_redirected_to "/app/network/hubs"
    assert_includes File.read(Rails.root.join("frontend/src/pages/network/Reseau.tsx")), %(href="/network/nova_skills")
  end
end
