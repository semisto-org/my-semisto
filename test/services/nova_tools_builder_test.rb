require "test_helper"

# ISC-1171 (#1185) — « @NOVA, NOTE ÇA COMME DEMANDE ».
#
# Le point dur de cet outil n'est pas la création : c'est l'ATTRIBUTION. Une
# demande déposée « par Nova » n'aurait personne à prévenir, personne à qui
# poser la question de clarification, et personne pour dire « oui, c'est réglé »
# à la fin. C'est donc l'humain qui parle qui en est l'auteur — Nova tient le
# stylo, et les notes internes le disent.
class NovaToolsBuilderTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @humain = users(:one)
    @projet = Project.create!(hub: @hub, name: "Jardin-forêt test", kind: "design", creator: @humain)
    @projet.project_memberships.find_or_create_by!(user: User.nova)
    @source = NovaTools::Source.new(label: "le chat du projet « Jardin-forêt test »",
                                    route: "campfires#show", path: "/campfires/42")
    @outils = NovaTools.new(hub: @hub, project: @projet, actor: User.nova,
                            human: @humain, source: @source)
  end

  def noter!(titre: "Il faudrait pouvoir imprimer la liste des plants", kind: "need",
             body: "Quand je prépare un chantier, j'ai besoin de la liste sur papier.")
    @outils.execute("create_builder_request", { "title" => titre, "kind" => kind, "body" => body })
  end

  test "l'outil n'est offert qu'à un humain" do
    assert_includes @outils.definitions.map { |t| t[:name] }, "create_builder_request"

    sans_humain = NovaTools.new(hub: @hub, project: @projet, actor: User.nova)
    refute_includes sans_humain.definitions.map { |t| t[:name] }, "create_builder_request"

    par_une_ia = NovaTools.new(hub: @hub, project: @projet, actor: User.nova, human: User.nova)
    refute_includes par_une_ia.definitions.map { |t| t[:name] }, "create_builder_request"
    assert_no_difference -> { BuilderRequest.count } do
      assert_match(/en mon propre nom/, par_une_ia.execute("create_builder_request",
                                                           { "title" => "x", "kind" => "need", "body" => "y" }))
    end
  end

  test "la demande est créée AU NOM de l'humain, dans le projet builder" do
    assert_difference -> { BuilderRequest.count }, 1 do
      noter!
    end
    recording = Recording.where(recordable_type: "BuilderRequest").order(:created_at).last
    assert_equal @humain, recording.creator, "jamais Nova"
    assert_equal Project.builder, recording.bucket
    assert_equal "Il faudrait pouvoir imprimer la liste des plants", recording.title
    assert_includes recording.recordable.body.to_s, "liste sur papier"
    assert recording.subscribed?(@humain), "l'auteur suit sa demande — c'est ainsi qu'il aura des nouvelles"
    assert Event.exists?(target: recording, actor: @humain, action: "created")
  end

  test "le contexte de la conversation est capté comme celui de la modale" do
    noter!
    demande = BuilderRequest.order(:created_at).last
    assert_equal "campfires#show", demande.route
    assert_equal "/campfires/42", demande.page_url
    assert_equal "projecto", demande.interface
    assert_equal @hub, demande.origin_hub
    assert demande.screen.present?, "la route se traduit en nom d'écran français"
  end

  test "la demande arrive DÉJÀ triée — Nova ne s'accuse pas réception à elle-même" do
    assert_no_enqueued_jobs(only: BuilderTriageJob) { noter! }
    assert BuilderRequest.order(:created_at).last.triaged_at.present?
  end

  test "la réponse de l'outil porte le lien de la demande" do
    resultat = noter!
    recording = Recording.where(recordable_type: "BuilderRequest").order(:created_at).last
    assert_includes resultat, "C'est noté"
    assert_includes resultat, Rails.application.routes.url_helpers.builder_request_path(recording)
  end

  test "les notes internes disent qui a demandé, et depuis où" do
    noter!
    notes = BuilderRequest.order(:created_at).last.builder_notes.to_s
    assert_includes notes, "Créée par Nova à la demande de #{@humain.display_name}"
    assert_includes notes, "Jardin-forêt test"
  end

  test "un type inconnu retombe sur « besoin » plutôt que d'échouer" do
    noter!(kind: "machin")
    assert_equal "need", BuilderRequest.order(:created_at).last.kind
  end

  test "un titre vide est refusé sans rien créer" do
    assert_no_difference -> { BuilderRequest.count } do
      assert_match(/titre/, noter!(titre: "   "))
    end
  end

  # ISC-1171 — « disponible dans les contextes chat, ping et commentaire » : les
  # trois passent par `NovaBrain.respond`, qui construit les outils avec
  # `triggered_by` comme personne qui parle.
  test "le catalogue envoyé au modèle porte l'outil dès qu'un humain déclenche" do
    outils_envoyes = nil
    reponse = { "stop_reason" => "end_turn", "content" => [ { "type" => "text", "text" => "ok" } ] }
    original_key = NovaBrain.method(:api_key)
    original_post = NovaBrain.method(:post)
    NovaBrain.define_singleton_method(:api_key) { "test-key" }
    NovaBrain.define_singleton_method(:post) { |_k, body, **_kw| outils_envoyes = body[:tools]; reponse }
    begin
      NovaBrain.respond(prompt: "@nova note ça", context: "", hub: @hub, project: @projet,
                        triggered_by: @humain, source: @source)
    ensure
      NovaBrain.define_singleton_method(:api_key, original_key)
      NovaBrain.define_singleton_method(:post, original_post)
    end
    assert_includes outils_envoyes.map { |t| t[:name] }, "create_builder_request"
  end
end
