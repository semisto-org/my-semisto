require "test_helper"

# ISC-1167/1170 (#1185) — NOVA CHEFFE DE PRODUIT, VUE DE L'ÉCRAN.
#
# Ce que les bancs de job ne disent pas : qu'un dépôt RÉEL (le formulaire de la
# modale, avec son contexte) enfile bien le tri, que ce tri ne laisse AUCUN mot
# de Nova sur la fiche (2026-10-11 : elle n'y parle que si on l'appelle), et que
# le ton se corrige depuis l'écran des savoirs globaux sans toucher au code.
class BuilderNovaTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @user = users(:two)
    @hub = hubs(:wallonie)
    @projet = Project.builder
    NovaBuilderVoice.ensure_skill!
  end

  def connecter!
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "déposer une demande depuis la modale enfile le tri de Nova" do
    connecter!

    assert_enqueued_with(job: BuilderTriageJob) do
      post builder_requests_path, params: { modal: 1, builder_request: {
        kind: "bug", title: "Le calendrier saute une semaine",
        body: "Vu ce matin : la semaine 34 manque.",
        page_url: "http://www.example.com/schedules/1", route: "schedules#show",
        interface: "projecto", viewport: "390x844" } }
    end
    assert_response :success
  end

  test "le tri de Nova ne laisse aucun mot sur la fiche" do
    demande = BuilderRequest.new(kind: "bug")
    recording = Recording.compose!(bucket: @projet, creator: @user, recordable: demande,
                                   title: "Le calendrier saute une semaine")
    demande.update!(body: "<div>La semaine 34 manque.</div>")

    original = NovaBrain.method(:respond)
    NovaBrain.define_singleton_method(:respond) do |**_kwargs|
      "Merci ! Si je comprends bien, le calendrier saute une semaine chez toi. Sur quel appareil ? — Nova"
    end
    begin
      BuilderTriageJob.perform_now(demande.id)
    ensure
      NovaBrain.define_singleton_method(:respond, original)
    end

    connecter!
    get builder_request_path(recording)
    assert_response :success
    assert_not_includes response.body, "Si je comprends bien"
    assert_equal 0, recording.comments.count
  end

  # ISC-1170 — le ton est ÉDITABLE, et c'est tout l'intérêt : « elle pose trop de
  # questions » se corrige dans un champ, pas dans un déploiement.
  test "le savoir de ton s'édite dans l'écran des savoirs globaux" do
    skill = NovaBuilderVoice.ensure_skill!
    @user.update!(superadmin: true)
    connecter!

    # La liste vit dans l'app (/app/network/nova) : la v1 y renvoie, et c'est
    # l'API de l'écran qui sert le savoir de ton.
    get network_nova_skills_path
    assert_redirected_to "/app/network/nova"
    get "/api/v1/network/nova_skills", headers: { "Origin" => "http://www.example.com" }
    assert_response :success
    assert_includes response.body, NovaBuilderVoice::SKILL_TITLE

    # L'édition reste en v1 : le formulaire porte le savoir de ton.
    get edit_network_nova_skill_path(skill, ancienne: 1)
    assert_response :success
    assert_includes response.body, NovaBuilderVoice::SKILL_TITLE

    patch network_nova_skill_path(skill), params: { nova_skill: {
      title: NovaBuilderVoice::SKILL_TITLE, usage: skill.usage, enabled: "1",
      body: "<div>Parle comme une jardinière pressée.</div>" } }
    assert_redirected_to "/app/network/nova"
    assert_includes NovaBuilderVoice.prompt, "jardinière pressée"
  end
end
