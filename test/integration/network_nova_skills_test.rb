require "test_helper"

# ISC-621 (#778) : les savoirs GLOBAUX de Nova et leurs dépôts GitHub, côté
# réseau. v2 : l'écran vit dans l'app (`/app/network/nova`) et écrit par
# `/api/v1/network/nova_skills` et `/api/v1/network/nova_skill_repos`.
#
# Ce que ce banc gèle :
#   • la PORTÉE : ce qu'on écrit ici a `hub_id` NULL et arrive dans
#     `NovaSkills.load` de DEUX hubs différents ;
#   • l'ISOLATION DANS LES DEUX SENS : rien d'un hub ne se lit ni ne s'écrit
#     ici, et aucun paramètre ne fabrique une ligne de hub ;
#   • la GARDE : superadmin seulement ; les écritures sont des gestes d'écran
#     (un jeton Bearer, même superadmin et scopé network, reçoit 403
#     `screen_only`) ;
#   • la v1 : la liste et l'ajout redirigent vers l'app ; le corps (pièces jointes
#     comprises) s'édite dans l'app.
class NetworkNovaSkillsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
  end

  def corps = response.parsed_body
  def ecran = { "Origin" => "http://www.example.com" }

  def connecter_superadmin
    @user.update!(superadmin: true)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def connecter_admin_de_hub
    sign_in_as @user # admin de Wallonie, mais PAS superadmin
    post switch_hub_path(@hub)
  end

  def jeton
    @user.update!(superadmin: true)
    { "Authorization" => "Bearer #{ApiToken.create!(user: @user, hub: nil, name: "réseau", scopes: %w[network]).raw_token}" }
  end

  # --- La garde --------------------------------------------------------------

  test "un non-superadmin est refusé, à l'écran v1 comme à l'API" do
    global = NovaSkill.create!(hub: nil, title: "Comment fonctionne Terranova", body: "<p>Un savoir.</p>")
    repo = NovaSkillRepo.create!(hub: nil, repo_url: "https://github.com/semisto/nova-skills")
    connecter_admin_de_hub

    [ network_nova_skills_path, new_network_nova_skill_path, edit_network_nova_skill_path(global, ancienne: 1) ].each do |path|
      get path
      assert_redirected_to root_path, path
    end

    get "/api/v1/network/nova_skills"
    assert_response :forbidden
    assert_no_difference -> { NovaSkill.count } do
      post "/api/v1/network/nova_skills", params: { nova_skill: { title: "Pirate", body: "<p>x</p>" } }, as: :json, headers: ecran
    end
    assert_response :forbidden
    patch "/api/v1/network/nova_skills/#{global.id}", params: { nova_skill: { title: "Détourné" } }, as: :json, headers: ecran
    assert_response :forbidden
    assert_equal "Comment fonctionne Terranova", global.reload.title
    assert_no_difference -> { NovaSkillRepo.count } do
      post "/api/v1/network/nova_skill_repos", params: { nova_skill_repo: { repo_url: "https://github.com/pirate/x" } }, as: :json, headers: ecran
      delete "/api/v1/network/nova_skill_repos/#{repo.id}", headers: ecran
    end
    assert_response :forbidden
  end

  test "un jeton Bearer ne lit ni n'écrit les savoirs du réseau : 403 screen_only" do
    global = NovaSkill.create!(hub: nil, title: "Comment fonctionne Terranova", body: "<p>Un savoir.</p>")
    repo = NovaSkillRepo.create!(hub: nil, repo_url: "https://github.com/semisto/nova-skills")
    auth = jeton

    writings = [
      -> { get "/api/v1/network/nova_skills", headers: auth },
      -> { post "/api/v1/network/nova_skills", params: { nova_skill: { title: "Par jeton", body: "<p>x</p>" } }, headers: auth },
      -> { patch "/api/v1/network/nova_skills/#{global.id}", params: { nova_skill: { title: "Par jeton" } }, headers: auth },
      -> { delete "/api/v1/network/nova_skills/#{global.id}", headers: auth },
      -> { post "/api/v1/network/nova_skill_repos", params: { nova_skill_repo: { repo_url: "https://github.com/x/y" } }, headers: auth },
      -> { delete "/api/v1/network/nova_skill_repos/#{repo.id}", headers: auth }
    ]
    assert_no_difference [ "NovaSkill.count", "NovaSkillRepo.count" ] do
      writings.each do |action|
        action.call
        assert_response :forbidden
        assert_equal "screen_only", corps.dig("error", "code")
      end
    end
    assert_equal "Comment fonctionne Terranova", global.reload.title
  end

  # --- La v1 -----------------------------------------------------------------

  test "la liste et l'ajout v1 mènent à l'app ; l'édition v1 reste pour les pièces jointes" do
    skill = NovaSkill.create!(hub: nil, title: "Brouillon", body: "<p>Version 1.</p>")
    connecter_superadmin

    get network_nova_skills_path
    assert_redirected_to "/app/network/nova"
    get new_network_nova_skill_path
    assert_redirected_to "/app/network/nova"

    get edit_network_nova_skill_path(skill, ancienne: 1)
    assert_response :success
    patch network_nova_skill_path(skill), params: { nova_skill: { title: "Version corrigée", enabled: "0" } }
    assert_redirected_to "/app/network/nova"
    skill.reload
    assert_equal "Version corrigée", skill.title
    assert_not skill.enabled
    assert_nil skill.hub_id
  end

  # --- Les savoirs globaux, depuis l'écran -------------------------------------

  test "l'écran lit les savoirs globaux, avec leur état, leur dernière modification et leur corps" do
    NovaSkill.create!(hub: nil, title: "Comment fonctionne Terranova", usage: "Toujours", body: "<p>Un savoir.</p>")
    NovaSkill.create!(hub: nil, title: "Savoir en pause", enabled: false, body: "<p>Repos.</p>")
    connecter_superadmin

    get "/api/v1/network/nova_skills"
    assert_response :success
    knowledge = corps.dig("network_nova", "skills")
    assert_equal [ "Comment fonctionne Terranova", "Savoir en pause" ], knowledge.map { |s| s["title"] }
    assert_equal [ true, false ], knowledge.map { |s| s["enabled"] }
    assert_equal "Toujours", knowledge.first["usage"]
    assert_includes knowledge.first["body_html"], "Un savoir."
    assert_nil knowledge.first["v1_edit_url"]
    assert_equal NovaSkill::MAX_BODY, corps.dig("network_nova", "max_body")
  end

  test "un savoir créé ici est global, et Nova l'emporte dans DEUX hubs différents" do
    connecter_superadmin

    assert_difference -> { NovaSkill.count }, 1 do
      post "/api/v1/network/nova_skills", as: :json, headers: ecran, params: { nova_skill: {
        title: "Comment fonctionne Terranova", usage: "Pour se repérer", enabled: true,
        body: "<p>Tout est un Recording.</p>"
      } }
    end
    assert_response :created

    skill = NovaSkill.order(:created_at).last
    assert_nil skill.hub_id, "un savoir créé sur l'écran réseau est GLOBAL"
    assert_equal NovaSkill::SAVOIR, skill.kind

    [ @hub, @autre_hub ].each do |hub|
      assert_includes NovaSkills.load(hub), "Comment fonctionne Terranova",
                      "le savoir global doit partir avec Nova dans #{hub.name}"
    end
  end

  test "un savoir global se modifie, se désactive et se retire" do
    skill = NovaSkill.create!(hub: nil, title: "Brouillon", body: "<p>Version 1.</p>")
    connecter_superadmin

    patch "/api/v1/network/nova_skills/#{skill.id}", as: :json, headers: ecran,
          params: { nova_skill: { title: "Version corrigée", enabled: false, body: "<p>Version 2.</p>" } }
    assert_response :success
    skill.reload
    assert_equal "Version corrigée", skill.title
    assert_not skill.enabled
    assert_includes skill.body.to_s, "Version 2."
    assert_nil skill.hub_id, "corriger un savoir global ne lui pose pas de hub"

    assert_difference -> { NovaSkill.count }, -1 do
      delete "/api/v1/network/nova_skills/#{skill.id}", headers: ecran
    end
    assert_response :no_content
  end

  test "un titre vide est un 422 qui le dit" do
    connecter_superadmin
    assert_no_difference -> { NovaSkill.count } do
      post "/api/v1/network/nova_skills", as: :json, headers: ecran, params: { nova_skill: { title: "", body: "<p>x</p>" } }
    end
    assert_response :unprocessable_content
    assert_equal "invalid", corps.dig("error", "code")
    assert corps.dig("error", "messages").any?
  end

  test "un corps qui porte une pièce jointe se reprend dans l'éditeur : source décrite, pièce gardée à l'enregistrement" do
    skill = NovaSkill.create!(hub: nil, title: "Avec pièce", body: "<p>Voir.</p>")
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "note.txt", content_type: "text/plain")
    skill.update!(body: %(<p>Voir.</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))
    connecter_superadmin

    get "/api/v1/network/nova_skills"
    list = corps.dig("network_nova", "skills").first
    assert_not list.key?("v1_edit_url"), "plus de renvoi vers l'ancienne interface"
    assert_includes list["body_source_html"], %(filename="note.txt")

    patch "/api/v1/network/nova_skills/#{skill.id}", as: :json, headers: ecran,
          params: { nova_skill: { title: "Avec pièce", body: list["body_source_html"].sub("Voir.", "Voir aussi.") } }
    assert_response :success
    assert_equal 1, skill.reload.body.body.attachments.size, "la pièce déjà jointe est gardée"
    assert_includes skill.body.to_s, "Voir aussi."

    patch "/api/v1/network/nova_skills/#{skill.id}", as: :json, headers: ecran,
          params: { nova_skill: { body: %(<p>Sans.</p><action-text-attachment sgid="#{blob.attachable_sgid}x"></action-text-attachment>) } }
    assert_response :success
    assert_equal 0, skill.reload.body.body.attachments.size, "un sgid inconnu ne s'attache jamais, la pièce retirée part"
  end

  test "un corps avec une vidéo brute s'édite : source avec jeton, la vidéo ressort intacte, une balise brute du client est retirée" do
    skill = NovaSkill.create!(hub: nil, title: "Avec vidéo", body: "<p>Avant</p>")
    ActionText::RichText.where(record: skill, name: "body").update_all(body: %(<p>Avant</p><video src="https://exemple.org/v.mp4"></video>))
    connecter_superadmin

    get "/api/v1/network/nova_skills"
    source = corps.dig("network_nova", "skills").first["body_source_html"]
    assert_includes source, "<bloc-garde"
    assert_not_includes source, "<video"

    patch "/api/v1/network/nova_skills/#{skill.id}", as: :json, headers: ecran, params: { nova_skill: { body: source.sub("Avant", "Après") } }
    assert_response :success
    assert_includes skill.reload.body.body.to_html, %(<video src="https://exemple.org/v.mp4"></video>)
    assert_includes skill.body.body.to_html, "Après"

    patch "/api/v1/network/nova_skills/#{skill.id}", as: :json, headers: ecran, params: { nova_skill: { body: %(<p>Neuf</p><iframe src="https://exemple.org/c"></iframe>) } }
    assert_response :success
    assert_no_match(/<iframe|<video/, skill.reload.body.body.to_html)
  end

  # --- L'isolation, dans le sens hub → réseau --------------------------------

  test "l'écran réseau ne lit ni n'écrit le savoir d'un hub" do
    of_the_hub = NovaSkill.create!(hub: @hub, title: "Tarifs de la pépinière", body: "<p>12 €.</p>")
    connecter_superadmin

    get "/api/v1/network/nova_skills"
    assert_not_includes corps.dig("network_nova", "skills").map { |s| s["id"] }, of_the_hub.id

    patch "/api/v1/network/nova_skills/#{of_the_hub.id}", as: :json, headers: ecran, params: { nova_skill: { title: "Détourné" } }
    assert_response :not_found
    delete "/api/v1/network/nova_skills/#{of_the_hub.id}", headers: ecran
    assert_response :not_found
    get edit_network_nova_skill_path(of_the_hub, ancienne: 1)
    assert_response :not_found
    assert_equal "Tarifs de la pépinière", of_the_hub.reload.title
  end

  test "un hub_id ou un kind glissés dans les paramètres ne fabriquent pas une ligne de hub" do
    connecter_superadmin
    post "/api/v1/network/nova_skills", as: :json, headers: ecran, params: { nova_skill: {
      title: "Tentative", body: "<p>x</p>", hub_id: @hub.id, kind: NovaSkill::MINUTES_TEMPLATE
    } }
    skill = NovaSkill.find_by!(title: "Tentative")
    assert_nil skill.hub_id, "hub_id ne se lit jamais des paramètres côté réseau"
    assert_equal NovaSkill::SAVOIR, skill.kind, "cet écran n'écrit que des savoirs"
  end

  # --- Les dépôts GitHub globaux ----------------------------------------------

  test "un dépôt global s'ajoute et se retire ; son jeton s'écrit et ne se relit pas" do
    connecter_superadmin

    assert_difference -> { NovaSkillRepo.count }, 1 do
      post "/api/v1/network/nova_skill_repos", as: :json, headers: ecran, params: { nova_skill_repo: {
        repo_url: "https://github.com/semisto/nova-skills", access_token: "ghp_secret"
      } }
    end
    assert_response :created
    assert_equal true, corps.dig("nova_skill_repo", "has_token")
    assert_no_match(/ghp_secret/, response.body)

    repo = NovaSkillRepo.order(:created_at).last
    assert_nil repo.hub_id, "un dépôt ajouté côté réseau est GLOBAL"
    assert repo.enabled
    assert_equal "ghp_secret", repo.access_token
    [ @hub, @autre_hub ].each { |hub| assert_includes NovaSkillRepo.for_hub(hub), repo }

    get "/api/v1/network/nova_skills"
    assert_equal [ "https://github.com/semisto/nova-skills" ], corps.dig("network_nova", "repos").map { |r| r["url"] }
    assert_no_match(/ghp_secret/, response.body)

    assert_difference -> { NovaSkillRepo.count }, -1 do
      delete "/api/v1/network/nova_skill_repos/#{repo.id}", headers: ecran
    end
    assert_response :no_content
  end

  test "un dépôt sans URL est un 422, sans planter" do
    connecter_superadmin
    assert_no_difference -> { NovaSkillRepo.count } do
      post "/api/v1/network/nova_skill_repos", as: :json, headers: ecran, params: { nova_skill_repo: { repo_url: "" } }
    end
    assert_response :unprocessable_content
    assert corps.dig("error", "messages").any?
  end

  test "le dépôt d'un hub ne se retire pas depuis le réseau" do
    of_the_hub = NovaSkillRepo.create!(hub: @hub, repo_url: "https://github.com/wallonie/skills")
    connecter_superadmin
    delete "/api/v1/network/nova_skill_repos/#{of_the_hub.id}", headers: ecran
    assert_response :not_found
    assert NovaSkillRepo.exists?(of_the_hub.id)
  end

  # --- L'entrée depuis l'accueil de /network ---------------------------------

  # v2 : /network atterrit sur l'écran React du réseau, qui porte le lien vers
  # les savoirs (`network-nova-skills-link`, gelé dans `pages/network/Reseau.test.tsx`).
  test "l'accueil de /network mène à l'écran du réseau, qui porte l'entrée des savoirs" do
    connecter_superadmin
    get network_root_path
    assert_redirected_to "/app/network/hubs"
    assert_includes File.read(Rails.root.join("frontend/src/pages/network/Network.tsx")), %(to="/network/nova")
  end

  # --- Dépôts : adresse GitHub exigée, un dépôt une fois ; corps assaini -----

  test "un dépôt exige une adresse GitHub : 422 avec la raison, rien n'est écrit" do
    connecter_superadmin
    assert_no_difference "NovaSkillRepo.count" do
      [ "https://exemple.org/semisto/nova", "http://github.com/semisto/nova", "https://github.com/semisto", "https://github.com/a/b/c", "javascript:alert(1)" ].each do |url|
        post "/api/v1/network/nova_skill_repos", params: { nova_skill_repo: { repo_url: url } }, headers: ecran, as: :json
        assert_response :unprocessable_content, url
        assert_equal "invalid", corps.dig("error", "code")
        assert_match(/adresse GitHub/, corps.dig("error", "messages").join(" "))
      end
    end
    post "/api/v1/network/nova_skill_repos", params: { nova_skill_repo: { repo_url: "https://github.com/semisto/nova/" } }, headers: ecran, as: :json
    assert_response :created
  end

  test "l'adresse se range sans espaces autour : la valeur stockée est celle que le doublon compare" do
    repo = NovaSkillRepo.create!(hub: nil, repo_url: "  https://github.com/semisto/nova-skills \n")
    assert_equal "https://github.com/semisto/nova-skills", repo.reload.repo_url
    duplicate = NovaSkillRepo.new(hub: nil, repo_url: " https://github.com/semisto/nova-skills/ ")
    assert_not duplicate.valid?
    assert_includes duplicate.errors[:base], "Ce dépôt est déjà enregistré."
  end

  test "le même dépôt ne s'enregistre pas deux fois : « Ce dépôt est déjà enregistré. »" do
    connecter_superadmin
    NovaSkillRepo.create!(hub: nil, repo_url: "https://github.com/semisto/nova-skills")
    assert_no_difference "NovaSkillRepo.count" do
      post "/api/v1/network/nova_skill_repos", params: { nova_skill_repo: { repo_url: "https://github.com/Semisto/nova-skills/" } }, headers: ecran, as: :json
    end
    assert_response :unprocessable_content
    assert_equal [ "Ce dépôt est déjà enregistré." ], corps.dig("error", "messages")
  end

  test "le corps d'un savoir sort assaini : pas de script, pas de gestionnaire d'événement" do
    connecter_superadmin
    NovaSkill.create!(hub: nil, title: "Savoir piégé", body: %(<div>Bonjour<script>alert(1)</script><a href="javascript:alert(2)" onclick="x()">lien</a></div>))
    get "/api/v1/network/nova_skills", headers: ecran
    assert_response :success
    html = corps.dig("network_nova", "skills").first["body_html"]
    assert_includes html, "Bonjour"
    assert_no_match(/<script|onclick|javascript:/i, html)
  end

  test "un fichier envoyé pour la session se joint au corps d'un savoir du réseau (sans hub dans la requête)" do
    connecter_superadmin
    bytes = "%PDF-1.4 savoir"
    post "/api/v1/direct_uploads", as: :json, headers: ecran,
         params: { filename: "guide.pdf", byte_size: bytes.bytesize, checksum: Digest::MD5.base64digest(bytes), content_type: "application/pdf" }
    assert_response :created, response.body
    booking = corps
    put booking["upload_url"], params: bytes, headers: booking["headers"]
    assert_response :no_content

    post "/api/v1/network/nova_skills", as: :json, headers: ecran,
         params: { title: "Avec pièce", body: %(<p>Voir.</p><action-text-attachment signed-id="#{booking["signed_id"]}"></action-text-attachment>) }
    assert_response :created, response.body
    assert_equal 1, NovaSkill.find(corps.dig("nova_skill", "id")).body.body.attachments.size
  end

  test "un signed_id étranger ne se joint pas au corps d'un savoir du réseau : 422 invalid_signed_id" do
    connecter_superadmin
    post "/api/v1/network/nova_skills", as: :json, headers: ecran,
         params: { title: "Faux", body: %(<action-text-attachment signed-id="inconnu"></action-text-attachment>) }
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", corps.dig("error", "code")
  end
end
