require "test_helper"

# Le corps d'un savoir de Nova s'édite en React avec ses pièces jointes (l'éditeur les garde, plus de
# renvoi vers la v1) ; un corps que l'éditeur ne sait pas garder reste tel quel (422 body_not_editable).
class HubSettingsNovaCorpsRicheTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze
  VIDEO = %(<p>Avant</p><img src="pomme.png">).freeze

  setup do
    @admin = users(:one)
    @membre = users(:two)
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
  end

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def corps = response.parsed_body

  def savoir_avec_piece
    skill = NovaSkill.create!(hub: @hub, title: "Avec pièce", body: "<p>Voir.</p>")
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "note.txt", content_type: "text/plain")
    skill.update!(body: %(<p>Voir.</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))
    [ skill, blob ]
  end

  test "l'écran lit la source du corps, pièces jointes décrites, sans adresse v1" do
    skill, = savoir_avec_piece
    connecter @admin
    get "/api/v1/my/hub/settings/nova"
    assert_response :success
    ligne = corps.dig("hub_nova_settings", "skills").find { |k| k["id"] == skill.id }
    assert_not ligne.key?("v1_edit_url")
    assert_includes ligne["body_source_html"], %(filename="note.txt")
  end

  test "la pièce déjà jointe se garde, un sgid inconnu ne s'attache jamais" do
    skill, blob = savoir_avec_piece
    connecter @admin
    source = CorpsRicheAvecPieces.source_html(skill.body)

    patch "/api/v1/hub_settings/nova_skills/#{skill.id}", as: :json, headers: ORIGINE, params: { nova_skill: { body: source.sub("Voir.", "Voir aussi.") } }
    assert_response :success
    assert_equal 1, skill.reload.body.body.attachments.size
    assert_includes skill.body.to_s, "Voir aussi."

    patch "/api/v1/hub_settings/nova_skills/#{skill.id}", as: :json, headers: ORIGINE,
          params: { nova_skill: { body: %(<p>Sans.</p><action-text-attachment sgid="#{blob.attachable_sgid}x"></action-text-attachment>) } }
    assert_response :success
    assert_equal 0, skill.reload.body.body.attachments.size
  end

  test "un corps avec une image d'adresse relative reste tel quel : source nulle, 422 body_not_editable, le reste se modifie" do
    skill = NovaSkill.create!(hub: @hub, title: "Avec image relative", body: "<p>Avant</p>")
    ActionText::RichText.where(record: skill, name: "body").update_all(body: VIDEO)
    connecter @admin

    get "/api/v1/my/hub/settings/nova"
    assert_nil corps.dig("hub_nova_settings", "skills").find { |k| k["id"] == skill.id }["body_source_html"]

    patch "/api/v1/hub_settings/nova_skills/#{skill.id}", as: :json, headers: ORIGINE, params: { nova_skill: { body: "<p>Écrasé</p>" } }
    assert_response :unprocessable_content
    assert_equal "body_not_editable", corps.dig("error", "code")
    assert_includes skill.reload.body.to_s, "pomme.png"

    patch "/api/v1/hub_settings/nova_skills/#{skill.id}", as: :json, headers: ORIGINE, params: { nova_skill: { title: "Renommé" } }
    assert_response :success
    assert_equal "Renommé", skill.reload.title
  end

  test "un corps avec une vidéo brute s'édite : la vidéo ressort intacte, une balise brute du client est retirée" do
    video = %(<video src="https://exemple.org/v.mp4"></video>)
    skill = NovaSkill.create!(hub: @hub, title: "Avec vidéo", body: "<p>Avant</p>")
    ActionText::RichText.where(record: skill, name: "body").update_all(body: %(<p>Avant</p>#{video}))
    connecter @admin

    get "/api/v1/my/hub/settings/nova"
    source = corps.dig("hub_nova_settings", "skills").find { |k| k["id"] == skill.id }["body_source_html"]
    assert_includes source, "<bloc-garde"
    assert_not_includes source, "<video"

    patch "/api/v1/hub_settings/nova_skills/#{skill.id}", as: :json, headers: ORIGINE, params: { nova_skill: { body: source.sub("Avant", "Après") } }
    assert_response :success
    assert_includes skill.reload.body.body.to_html, video
    assert_includes skill.body.body.to_html, "Après"

    patch "/api/v1/hub_settings/nova_skills/#{skill.id}", as: :json, headers: ORIGINE, params: { nova_skill: { body: %(<p>Neuf</p><iframe src="https://exemple.org/c"></iframe>) } }
    assert_response :success
    assert_no_match(/<iframe|<video/, skill.reload.body.body.to_html)
  end

  test "un membre n'écrit pas, et le savoir d'un autre hub reste un 404" do
    etranger = NovaSkill.create!(hub: @autre_hub, title: "Ailleurs", body: "<p>x</p>")
    connecter @membre
    patch "/api/v1/hub_settings/nova_skills/#{etranger.id}", as: :json, headers: ORIGINE, params: { nova_skill: { body: "<p>y</p>" } }
    assert_response :forbidden

    connecter @admin
    patch "/api/v1/hub_settings/nova_skills/#{etranger.id}", as: :json, headers: ORIGINE, params: { nova_skill: { body: "<p>y</p>" } }
    assert_response :not_found
    assert_includes etranger.reload.body.to_s, "x"
  end
end
