require "test_helper"

# Le masquage d'outils du 2026-08-03 (décision Michael).
#
# MASQUER n'est pas SUPPRIMER, et le projet tient deux listes qui disent deux
# choses différentes (`app/models/tool.rb`) :
#
#   - `HIDDEN_KINDS` — l'outil disparaît de la vue là où il est DÉJÀ installé.
#     Aujourd'hui : Check-ins.
#   - `UNINSTALLABLE_KINDS` — on ne peut plus en ajouter, mais ceux qui existent
#     restent visibles. Aujourd'hui, en plus de Check-ins : Participants, Palette
#     végétale, Plan, Transferts d'e-mails.
#
# Ce fichier épingle les DEUX portes d'entrée (le sélecteur de la page projet et
# le sélecteur de création de projet, que l'API partage) et la disparition côté
# affichage. Sans lui, un troisième écran qui liste des outils réintroduirait
# tranquillement ce que les deux premiers masquent — c'est exactement comme ça
# qu'un masquage s'effrite.
class OutilsMasquesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Verger conservatoire", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  MASQUES_DU_SELECTEUR = %w[questionnaire participant_list palette plan inbox].freeze

  test "le sélecteur « Ajouter un outil » n'offre plus les cinq types retirés" do
    get edit_project_path(@project, ancienne: 1)
    assert_response :success

    valeurs = css_select("[data-testid=add-tool-form] select option").map { |o| o["value"] }.compact_blank
    assert_equal Tool::INSTALLABLE_KINDS - Tool::OFF_DOCK_KINDS - Tool::OFF_TAB_KINDS, valeurs,
      "le sélecteur doit suivre `Tool::INSTALLABLE_KINDS` (moins le Chat, qui a son bouton, et le Calendrier, qui vit au calendrier du hub) — recopié à la main, il en dérive"

    MASQUES_DU_SELECTEUR.each do |kind|
      assert_not_includes valeurs, kind, "#{kind} ne doit plus être proposé à l'installation"
    end
  end

  test "le sélecteur garde les outils de travail, et « Lien externe » en dernier" do
    get edit_project_path(@project, ancienne: 1)

    valeurs = css_select("[data-testid=add-tool-form] select option").map { |o| o["value"] }.compact_blank
    %w[message_board todoset vault card_table reporting].each do |kind|
      assert_includes valeurs, kind
    end
    # Le Chat a quitté le sélecteur (2026-10-05) : il s'active depuis son bouton.
    assert_not_includes valeurs, "campfire"
    # Le Calendrier aussi (2026-10-29) : il vit au calendrier du hub, et le
    # premier événement l'installe s'il manque.
    assert_not_includes valeurs, "schedule"
    assert_equal "external_link", valeurs.last,
      "« Lien externe » déplie un champ de plus : au milieu de la liste, le formulaire saute en cours de choix"
  end

  # L'assertion porte sur le LIEN de la tuile, pas sur le nom de l'outil : un nom
  # français traverse `response.body` échappé (« Météo d&#39;équipe »), si bien
  # qu'un `assert_no_match` sur le texte brut passe au vert que l'outil soit
  # masqué ou non. C'est cette anti-sonde qui l'a montré — le test ne prouvait
  # rien avant.
  test "un Check-ins déjà installé ne se rend plus sur l'accueil de projet" do
    outil = @project.install_tool!(kind: "questionnaire", name: "Meteo equipe", creator: @user)
    assert outil.persisted?, "l'outil existe toujours en base : on masque, on ne détruit pas"

    get project_path(@project, ancienne: 1)
    assert_response :success
    assert_select "a[href=?]", questionnaire_path(outil.root_recording), 0,
      "un outil masqué ne doit pas garder sa tuile sur l'accueil du projet"
    assert_no_match(/Meteo equipe/, response.body)

    # …et son adresse v1 mène au projet en React (pas d'écran React pour ce
    # outil caché) : la donnée n'est pas détruite, l'écran v1 est retiré.
    get questionnaire_path(outil.root_recording)
    assert_redirected_to "/app/projects/#{@project.id}"
  end

  test "un outil non masqué garde sa tuile" do
    outil = @project.install_tool!(kind: "todoset", name: "Les taches du verger", creator: @user)

    get project_path(@project, ancienne: 1)
    # #634 : une tuile porte h2>a + corps-lien — SAUF la tuile À faire (#493),
    # dont le corps AGIT (cases à cocher) : son seul lien vers l'outil est le titre.
    assert_select "a[href=?]", todoset_path(outil.root_recording), 1,
      "le masquage doit être borné aux types listés, sinon il emporte tout"
    assert_match(/Les taches du verger/, response.body)
  end

  test "la création de projet n'offre ni n'installe Check-ins" do
    get "/api/v1/my/projects/new", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    formulaire = JSON.parse(response.body)["new_project"]
    kinds = formulaire["outils"].map { _1["kind"] }
    assert_not_includes Project::PICKABLE_TOOLS.keys, "questionnaire"
    assert_not_includes kinds, "questionnaire"
    assert_not_includes formulaire["outils_toujours"], "questionnaire"
    assert_includes kinds, "todoset"

    # Et le filtre du contrôleur tient même si la case est FORGÉE dans la requête :
    # une liste retirée du formulaire n'est pas une liste refusée par le serveur.
    assert_difference -> { Project.count }, 1 do
      post projects_path, params: { project: { name: "Nouveau cercle", kind: "circle" },
                                    tools: %w[todoset questionnaire] }
    end
    nouveau = Project.order(:created_at).last
    assert_not_includes nouveau.tools.map(&:kind), "questionnaire",
      "la trousse dérive de PICKABLE_TOOLS : un POST forgé ne doit pas la contourner"
    assert_includes nouveau.tools.map(&:kind), "todoset"
  end

  # L'API partage `Project::PICKABLE_TOOLS` avec l'écran. Si elle ne suivait pas,
  # elle réinstallerait par un POST ce que l'écran vient de masquer — le défaut
  # exact qu'on a déjà payé sur les invariants de la spine.
  test "l'API ne réinstalle pas un outil masqué par la trousse par défaut" do
    jeton = ApiToken.create!(user: @user, hub: @hub, name: "test", scopes: %w[projecto])
    entete = { "Authorization" => "Bearer #{jeton.raw_token}" }

    post "/api/v1/projects", params: { name: "Via API", kind: "circle" }, headers: entete, as: :json
    assert_response :created
    kinds = JSON.parse(response.body)["project"]["tools"].map { |t| t["kind"] }
    assert_not_includes kinds, "questionnaire", "la trousse par défaut de l'API doit suivre le masquage"
    assert_includes kinds, "todoset"

    # Et un client qui le DEMANDE explicitement ne l'obtient pas davantage.
    post "/api/v1/projects", params: { name: "Via API bis", kind: "circle", tools: %w[todoset questionnaire] },
         headers: entete, as: :json
    assert_response :created
    assert_equal %w[todoset], JSON.parse(response.body)["project"]["tools"].map { |t| t["kind"] }
  end
end
