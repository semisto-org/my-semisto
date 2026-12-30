require "test_helper"

# ISC-618/835 (D4) — les savoirs de Nova et ses GABARITS DE COMPTE RENDU
# s'éditent en Adminland, dans le même écran : c'est le même objet, seul son
# emploi diffère. Admins du hub seulement, portée hub stricte.
class HubSettingsNovaSkillsTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)
    @membre = users(:two)
    @hub = hubs(:wallonie)
    @type = @hub.meeting_types.create!(name: "Semisto Day")
  end

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  # L'index est en React : la page v1 y redirige, et l'API (`/my/hub/settings/nova`) dit ce
  # qu'il affiche.
  def nova_api
    get "/api/v1/my/hub/settings/nova"
    assert_response :success
    JSON.parse(response.body)["hub_nova_settings"]
  end

  test "la page v1 de l'index redirige vers l'écran Nova en React" do
    connecter @admin
    get hub_settings_nova_skills_path
    assert_redirected_to "/app/hub/settings/nova"
  end

  test "l'écran liste savoirs et gabarits, et dit à quoi chaque gabarit s'applique" do
    NovaSkill.create!(hub: @hub, title: "Tarifs pépinière", body: "Un tarif.")
    NovaSkill.create!(hub: @hub, title: "Compte rendu Semisto", kind: NovaSkill::MINUTES_TEMPLATE, body: "## Plan")
    NovaSkill.create!(hub: @hub, title: "CR Semisto Day", kind: NovaSkill::MINUTES_TEMPLATE,
                      meeting_type: @type, body: "## Plan du jour")

    connecter @admin
    nova = nova_api
    assert_equal [ "Tarifs pépinière" ], nova["skills"].map { |k| k["title"] }
    assert_equal 2, nova["templates"].size
    reaches = nova["templates"].map { |k| k["meeting_type"]&.fetch("name") }
    assert_includes reaches, nil, "le gabarit par défaut du hub n'a pas de type de réunion"
    assert_includes reaches, "Semisto Day"
  end

  test "un gabarit de compte rendu se crée, se corrige et se retire" do
    connecter @admin

    assert_difference -> { NovaSkill.gabarits.count }, 1 do
      post hub_settings_nova_skills_path, params: { nova_skill: {
        title: "Compte rendu Semisto Day", kind: NovaSkill::MINUTES_TEMPLATE,
        meeting_type_id: @type.id, enabled: "1", body: "<p>## L'essentiel</p>"
      } }
    end
    skill = NovaSkill.gabarits.last
    assert_equal @hub, skill.hub
    assert_equal @type, skill.meeting_type
    assert_equal skill, NovaSkill.minutes_template_for(@hub, @type)

    patch hub_settings_nova_skill_path(skill), params: { nova_skill: { meeting_type_id: "" } }
    assert_nil skill.reload.meeting_type_id, "vide = le gabarit par défaut du hub"

    assert_difference -> { NovaSkill.count }, -1 do
      delete hub_settings_nova_skill_path(skill)
    end
  end

  test "un savoir avec un type de réunion est refusé — et l'écran le dit" do
    connecter @admin
    post hub_settings_nova_skills_path, params: { nova_skill: {
      title: "Tarifs", kind: NovaSkill::SAVOIR, meeting_type_id: @type.id, body: "<p>Un tarif.</p>"
    } }
    assert_response :unprocessable_content
    assert_select "[data-testid=nova-skill-errors]"
  end

  test "l'écran est réservé aux admins du hub" do
    connecter @membre
    get hub_settings_nova_skills_path
    assert_redirected_to root_path
  end

  test "un savoir d'un autre hub reste introuvable ici" do
    foreign = NovaSkill.create!(hub: hubs(:catalunya), title: "Savoir voisin", body: "…")
    connecter @admin
    get edit_hub_settings_nova_skill_path(foreign)
    assert_response :not_found
  end

  # ── ISC-620 (#777) — l'écran de hub ────────────────────────────────────────

  test "un savoir se crée depuis l'écran et revient à l'index avec un flash" do
    connecter @admin

    assert_difference -> { NovaSkill.savoirs.count }, 1 do
      post hub_settings_nova_skills_path, params: { nova_skill: {
        title: "Tarifs pépinière", usage: "quand on demande un prix",
        kind: NovaSkill::SAVOIR, enabled: "1", body: "<p>Un scion : 12 €.</p>"
      } }
    end
    assert_redirected_to hub_settings_nova_skills_path
    assert_equal "Savoir ajouté.", flash[:notice]

    skill = NovaSkill.savoirs.order(:created_at).last
    assert_equal @hub, skill.hub
    assert_equal "quand on demande un prix", skill.usage
  end

  test "l'index rend le titre, l'usage, l'état et la date de dernière modification" do
    NovaSkill.create!(hub: @hub, title: "Tarifs pépinière", usage: "quand on demande un prix", body: "12 €.")
    NovaSkill.create!(hub: @hub, title: "Brouillon", enabled: false, body: "Pas prêt.")

    connecter @admin
    knowledge = nova_api["skills"].index_by { |k| k["title"] }

    assert_equal [ "Brouillon", "Tarifs pépinière" ], knowledge.keys.sort
    assert_equal "quand on demande un prix", knowledge["Tarifs pépinière"]["usage"]
    assert_equal [ false, true ], [ knowledge["Brouillon"]["enabled"], knowledge["Tarifs pépinière"]["enabled"] ]
    knowledge.each_value { |k| assert_match(/\A\d{4}-\d{2}-\d{2}\z/, k["updated_on"], "chaque savoir dit quand il a bougé") }
  end

  test "les savoirs globaux se lisent ici, sans un seul geste d'édition" do
    global = NovaSkill.create!(hub: nil, title: "Comment fonctionne Terranova",
                               usage: "quand on demande comment ça marche", body: "Tout est un recording.")

    connecter @admin
    the_global = nova_api["network_skills"]
    assert_equal [ "Comment fonctionne Terranova" ], the_global.map { |k| k["title"] }
    assert_equal "quand on demande comment ça marche", the_global.first["usage"]
    assert_not_includes nova_api["skills"].map { |k| k["id"] }, global.id, "un savoir global ne se range pas parmi ceux du hub"
    get edit_hub_settings_nova_skill_path(global)
    assert_response :not_found
  end

  test "un savoir se coupe et se rallume depuis l'index, sans ouvrir le formulaire" do
    skill = NovaSkill.create!(hub: @hub, title: "Tarifs pépinière", body: "12 €.")
    connecter @admin

    patch toggle_hub_settings_nova_skill_path(skill)
    assert_redirected_to hub_settings_nova_skills_path
    assert_not skill.reload.enabled
    assert_equal "Savoir coupé : Nova ne l'emporte plus.", flash[:notice]

    patch toggle_hub_settings_nova_skill_path(skill)
    assert skill.reload.enabled
    assert_equal "Savoir activé : Nova l'emporte à nouveau.", flash[:notice]
  end

  test "un savoir du hub s'édite, et l'index montre la correction" do
    skill = NovaSkill.create!(hub: @hub, title: "Tarifs pépinière", body: "<p>Un scion : 10 €.</p>")
    connecter @admin

    patch hub_settings_nova_skill_path(skill), params: { nova_skill: {
      title: "Tarifs pépinière 2027", usage: "au téléphone", body: "<p>Un scion : 12 €.</p>"
    } }
    assert_redirected_to hub_settings_nova_skills_path
    assert_equal "Tarifs pépinière 2027", skill.reload.title

    assert_equal [ "Tarifs pépinière 2027" ], nova_api["skills"].map { |k| k["title"] }
  end

  # Un savoir GLOBAL n'est à aucun hub : il ne s'édite pas d'ici, et l'URL
  # forgée ne rend pas une erreur serveur mais un 404 — cette ressource
  # n'existe pas DANS CE HUB.
  test "un savoir global ne s'édite, ne se coupe ni ne se supprime depuis un hub" do
    global = NovaSkill.create!(hub: nil, title: "Savoir du réseau", body: "…")
    connecter @admin

    get edit_hub_settings_nova_skill_path(global)
    assert_response :not_found

    patch hub_settings_nova_skill_path(global), params: { nova_skill: { title: "Détourné" } }
    assert_response :not_found

    patch toggle_hub_settings_nova_skill_path(global)
    assert_response :not_found

    assert_no_difference -> { NovaSkill.count } do
      delete hub_settings_nova_skill_path(global)
    end
    assert_response :not_found
    assert_equal "Savoir du réseau", global.reload.title
  end

  test "le savoir d'un AUTRE hub ne se corrige ni ne se supprime d'ici" do
    foreign = NovaSkill.create!(hub: hubs(:catalunya), title: "Savoir voisin", body: "…")
    connecter @admin

    patch hub_settings_nova_skill_path(foreign), params: { nova_skill: { title: "Détourné" } }
    assert_response :not_found

    assert_no_difference -> { NovaSkill.count } do
      delete hub_settings_nova_skill_path(foreign)
    end
    assert_response :not_found
    assert_equal "Savoir voisin", foreign.reload.title
  end

  test "un savoir du hub se supprime, et le bouton demande confirmation" do
    skill = NovaSkill.create!(hub: @hub, title: "Périmé", body: "…")
    connecter @admin

    # La confirmation avant de retirer est dans l'écran React (`NovaSettings.test.tsx`).
    assert_difference -> { NovaSkill.count }, -1 do
      delete hub_settings_nova_skill_path(skill)
    end
    assert_equal "Savoir retiré.", flash[:notice]
  end

  # v2 (C7) : la carte ouvre l'écran Nova de l'app React.
  test "la carte « Savoirs de Nova » ouvre l'écran depuis les paramètres du hub" do
    connecter @admin
    get hub_settings_root_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=hub-settings-nova-skills-link][href=?]", "/app/hub/settings/nova"
  end

  # LA SONDE qui prouve que l'écran pilote Nova, et pas seulement une table :
  # ce qu'un admin écrit ici part dans le prompt système au message suivant.
  test "un savoir écrit depuis l'écran arrive dans le prompt de Nova" do
    Rails.cache.clear
    connecter @admin

    post hub_settings_nova_skills_path, params: { nova_skill: {
      title: "Horaires de la pépinière", usage: "quand on demande quand venir",
      kind: NovaSkill::SAVOIR, enabled: "1", body: "<p>Ouvert le samedi de 9 h à 12 h.</p>"
    } }
    assert_redirected_to hub_settings_nova_skills_path

    blob = NovaSkills.load(@hub)
    assert_includes blob, "## Horaires de la pépinière"
    assert_includes blob, "_Quand l'utiliser : quand on demande quand venir_"
    assert_includes blob, "Ouvert le samedi de 9 h à 12 h."

    # …et un savoir coupé en sort, toujours par l'écran.
    patch toggle_hub_settings_nova_skill_path(NovaSkill.savoirs.order(:created_at).last)
    assert_not_includes NovaSkills.load(@hub), "Horaires de la pépinière"
  ensure
    Rails.cache.clear
  end
  # ── Mémoire d'équipe ────────────────────────────────────────────────────────

  test "les propositions de Nova s'affichent en tête, se valident ou se refusent" do
    to_validate = NovaSkill.create!(hub: @hub, title: "Tarif régie", body: "80 €/h", pending: true, enabled: false,
                                  proposed_by: @membre)
    to_refuse = NovaSkill.create!(hub: @hub, title: "Rumeur", body: "Passager", pending: true, enabled: false)

    connecter @admin
    nova = nova_api
    assert_equal [ "Tarif régie", "Rumeur" ], nova["proposals"].map { |k| k["title"] }
    assert_not_includes nova["skills"].map { |k| k["title"] }, "Tarif régie"

    patch approve_hub_settings_nova_skill_path(to_validate)
    assert_redirected_to hub_settings_nova_skills_path
    assert to_validate.reload.enabled
    assert_not to_validate.pending

    assert_difference -> { NovaSkill.count }, -1 do
      delete hub_settings_nova_skill_path(to_refuse)
    end
  end

  test "un membre non admin ne valide rien" do
    skill = NovaSkill.create!(hub: @hub, title: "Tarif", body: "80 €/h", pending: true, enabled: false)
    connecter @membre
    patch approve_hub_settings_nova_skill_path(skill)
    assert skill.reload.pending
  end
end
