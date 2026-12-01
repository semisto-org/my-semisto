require "test_helper"

# ISC-1167→1169/1172 (#1185) — L'ACCUEIL D'UNE DEMANDE, PAR NOVA.
#
# Nova est BOUCHONNÉE de bout en bout (`NovaBrain.respond` remplacé le temps du
# test) : aucun appel réseau ne part d'ici, jamais. Le bouchon reçoit les vrais
# outils et peut donc les appeler comme le modèle le ferait — c'est ainsi qu'on
# mesure ce que `report_duplicates` et `apply_tags` font RÉELLEMENT.
class BuilderTriageJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @auteur = users(:one)
    @projet = Project.builder
    @hub_produit = Hub.product!
    NovaBuilderVoice.ensure_skill!
  end

  # Remplace `NovaBrain.respond` pour la durée du bloc. `captures` recueille les
  # arguments reçus, pour qu'un test puisse affirmer ce qui est parti au modèle.
  def with_nova(reponses, captures = [])
    file = Array(reponses).dup
    original = NovaBrain.method(:respond)
    NovaBrain.define_singleton_method(:respond) do |**kwargs|
      captures << kwargs
      suite = file.shift || "…"
      suite.respond_to?(:call) ? suite.call(kwargs) : suite
    end
    yield
  ensure
    NovaBrain.define_singleton_method(:respond, original)
  end

  def composer!(titre:, corps: "Vu ce matin, la semaine 34 manque.", kind: "bug", creator: nil, **attrs)
    demande = BuilderRequest.new(kind: kind, **attrs)
    recording = Recording.compose!(bucket: @projet, creator: creator || @auteur,
                                   recordable: demande, title: titre)
    demande.update!(body: "<div>#{corps}</div>")
    recording
  end

  # Ce que le modèle écrirait s'il désobéissait : un accueil avec une question.
  # Rien de cela ne doit jamais atteindre la demande.
  ACCUSE = "Merci ! Si je comprends bien, le calendrier saute une semaine sur ton téléphone. " \
           "Sur quel écran l'as-tu vu ? — Nova".freeze

  # ── ISC-1167 — l'enfilage ──────────────────────────────────────────────────

  test "déposer une demande enfile le triage" do
    assert_enqueued_with(job: BuilderTriageJob) { composer!(titre: "Le calendrier saute une semaine") }
  end

  test "un import n'enfile RIEN — on ne remercie pas six semaines plus tard" do
    assert_no_enqueued_jobs(only: BuilderTriageJob) do
      demande = BuilderRequest.new(kind: "bug")
      demande.importing = true
      Recording.compose!(bucket: @projet, creator: @auteur, recordable: demande, title: "Retour d'août")
    end
  end

  test "une demande créée par une IA n'enfile rien — Nova ne s'accuse pas réception à elle-même" do
    assert_no_enqueued_jobs(only: BuilderTriageJob) do
      composer!(titre: "Notée par Nova", creator: User.nova)
    end
  end

  test "une demande qui arrive DÉJÀ triée n'enfile rien" do
    assert_no_enqueued_jobs(only: BuilderTriageJob) do
      composer!(titre: "Déjà vue", triaged_at: Time.current)
    end
  end

  # ── 2026-10-11 — Nova trie en coulisse, elle ne parle pas ────────────────

  test "le job ne poste RIEN dans le fil, n'abonne pas Nova, et marque la demande triée" do
    recording = composer!(titre: "Le calendrier saute une semaine")

    with_nova([ ACCUSE ]) do
      assert_no_difference -> { recording.comments.count } do
        BuilderTriageJob.perform_now(recording.recordable_id)
      end
    end

    assert_not recording.subscribed?(User.nova), "sans abonnement, pas de suivi (#753)"
    assert recording.recordable.reload.triaged_at.present?
  end

  test "un second passage n'appelle plus le modèle — le registre est triaged_at" do
    recording = composer!(titre: "Le calendrier saute une semaine")
    captures = []
    with_nova([ ACCUSE, ACCUSE ], captures) do
      BuilderTriageJob.perform_now(recording.recordable_id)
      BuilderTriageJob.perform_now(recording.recordable_id)
    end
    assert_equal 1, captures.size
  end

  test "ce qui part au modèle : la demande, son type, son corps, et l'interdit de parler" do
    recording = composer!(titre: "Le calendrier saute une semaine", corps: "La semaine 34 manque.")
    captures = []
    with_nova([ ACCUSE ], captures) { BuilderTriageJob.perform_now(recording.recordable_id) }

    prompt = captures.first[:prompt]
    assert_includes prompt, "Le calendrier saute une semaine"
    assert_includes prompt, "La semaine 34 manque."
    assert_includes prompt, "Bug"
    assert_includes prompt, "AUCUNE question"
    assert_includes prompt, NovaBrain::SILENCE
    assert_equal @auteur, captures.first[:triggered_by]
  end

  test "sans clé API, rien n'est posté et la demande reste à trier" do
    recording = composer!(titre: "Le calendrier saute")
    with_nova([ NovaBrain::PLACEHOLDER ]) do
      assert_no_difference -> { recording.comments.count } do
        BuilderTriageJob.perform_now(recording.recordable_id)
      end
    end
    assert_nil recording.recordable.reload.triaged_at, "elle sera triée quand Nova sera configurée"
  end

  # ── ISC-1168 — les doublons ────────────────────────────────────────────────

  test "les demandes voisines sont soumises au modèle, avec un outil pour les désigner" do
    voisine = composer!(titre: "Le calendrier saute une semaine sur mobile")
    voisine.recordable.update!(triaged_at: Time.current)
    recording = composer!(titre: "Le calendrier saute une semaine")

    captures = []
    with_nova([ ACCUSE ], captures) { BuilderTriageJob.perform_now(recording.recordable_id) }

    assert_includes captures.first[:prompt], "##{voisine.id}"
    outils = captures.first[:tools].definitions.map { |t| t[:name] }
    assert_includes outils, "report_duplicates"
    assert_includes outils, "apply_tags"
  end

  test "un doublon désigné : étiquette posée, note interne — AUCUNE fusion, AUCUN commentaire" do
    voisine = composer!(titre: "Le calendrier saute une semaine sur mobile")
    voisine.recordable.update!(triaged_at: Time.current)
    recording = composer!(titre: "Le calendrier saute une semaine")

    reponse = ->(kwargs) {
      kwargs[:tools].execute("report_duplicates", { "ids" => [ voisine.id ], "reason" => "même semaine manquante" })
      ACCUSE
    }
    with_nova([ reponse ]) { BuilderTriageJob.perform_now(recording.recordable_id) }

    demande = recording.recordable.reload
    assert_includes demande.tags.map(&:name), NovaTools::TAG_DOUBLON
    assert_includes demande.builder_notes.to_s, "doublon possible de ##{voisine.id}"
    assert_includes demande.builder_notes.to_s, "même semaine manquante"

    assert_equal 0, recording.comments.count, "le doublon se signale en coulisse, pas dans le fil"

    assert_equal "new", demande.status, "Nova ne fusionne JAMAIS"
    assert_nil demande.merged_into_id
    assert_equal "new", voisine.recordable.reload.status
  end

  test "sans candidat, pas d'outil de doublon" do
    recording = composer!(titre: "Une gêne parfaitement inédite ici")
    captures = []
    with_nova([ ACCUSE ], captures) { BuilderTriageJob.perform_now(recording.recordable_id) }

    refute_includes captures.first[:tools].definitions.map { |t| t[:name] }, "report_duplicates"
  end

  # ── ISC-1169 — les étiquettes et le type ───────────────────────────────────

  test "trois étiquettes existantes posées, la quatrième ignorée, l'inconnue proposée" do
    %w[Mobile Calendrier Urgent Formations].each { |nom| Tag.create!(hub: @hub_produit, name: nom) }
    recording = composer!(titre: "Le calendrier saute")

    reponse = ->(kwargs) {
      kwargs[:tools].execute("apply_tags",
                             { "names" => [ "Mobile", "Calendrier", "Urgent", "Formations", "Tableau Kanban" ] })
      ACCUSE
    }
    with_nova([ reponse ]) { BuilderTriageJob.perform_now(recording.recordable_id) }

    demande = recording.recordable.reload
    assert_equal 3, demande.tags.count, "au plus trois"
    assert_not_includes demande.tags.map(&:name), "Tableau Kanban", "Nova ne crée jamais d'étiquette"
    assert_not Tag.exists?(hub_id: @hub_produit.id, name: "Tableau Kanban")
    assert_includes demande.builder_notes.to_s, "suggère une étiquette « Tableau Kanban »"
  end

  test "le type choisi par la personne ne bouge pas — l'avis de Nova va en note" do
    recording = composer!(titre: "Le calendrier saute", kind: "idea")

    reponse = ->(kwargs) {
      kwargs[:tools].execute("suggest_kind", { "kind" => "bug" })
      ACCUSE
    }
    with_nova([ reponse ]) { BuilderTriageJob.perform_now(recording.recordable_id) }

    demande = recording.recordable.reload
    assert_equal "idea", demande.kind
    assert_includes demande.builder_notes.to_s, "ressemble plutôt à Bug"
  end

  # ── 2026-10-11 — sur le Builder, Nova ne parle que si on l'appelle ─────────

  test "la réponse de l'auteur ne convoque PAS Nova" do
    recording = composer!(titre: "Le calendrier saute")
    with_nova([ ACCUSE ]) { BuilderTriageJob.perform_now(recording.recordable_id) }

    assert_no_enqueued_jobs(only: NovaCommentReplyJob) do
      recording.comment!(creator: @auteur, body: "<div>C'était sur mon téléphone.</div>")
    end
  end

  test "citée, Nova répond — mais elle ne suit pas les échanges d'après" do
    recording = composer!(titre: "Le calendrier saute")
    recording.subscribe!(User.nova) # comme après une première réponse de sa part

    assert_enqueued_with(job: NovaCommentReplyJob) do
      recording.comment!(creator: @auteur, body: "<div>@nova tu peux regarder ?</div>")
    end
    assert_no_enqueued_jobs(only: NovaCommentReplyJob) do
      recording.comment!(creator: @auteur, body: "<div>Merci, c'est réglé.</div>")
    end
  end

  test "une note de statut ne convoque pas Nova" do
    recording = composer!(titre: "Le calendrier saute")
    with_nova([ ACCUSE ]) { BuilderTriageJob.perform_now(recording.recordable_id) }
    batisseur = User.create!(email_address: "batisseur-triage@example.com", password: "password",
                             first_name: "Bea", last_name: "Bâtisseuse")
    InterfaceGrant.create!(user: batisseur, interface: "builder", hub: nil)

    assert_no_enqueued_jobs(only: NovaCommentReplyJob) do
      recording.recordable.transition!(to: "considering", by: batisseur, note: "On regarde ça cette semaine.")
    end
  end

  # ── L'ISOLATION ────────────────────────────────────────────────────────────
  #
  # Le Builder est GLOBAL : ce que Nova y note est lu par tout le réseau.
  # Ses outils doivent donc rester dans le hub produit — s'ils voyaient le hub
  # d'origine, un contenu wallon pourrait ressortir dans une note que la
  # Catalogne lit. C'est LE test anti-fuite de cette tranche.
  test "les outils du triage ne voient rien du hub d'origine de la demande" do
    autre = Project.create!(hub: hubs(:catalunya), name: "Cercle catalan", kind: "circle", creator: @auteur)
    Recording.compose!(bucket: autre, creator: @auteur, recordable: MessageBoard.new, title: "Secret Catalunya")
    recording = composer!(titre: "Le calendrier saute", origin_hub: hubs(:catalunya))

    captures = []
    with_nova([ ACCUSE ], captures) { BuilderTriageJob.perform_now(recording.recordable_id) }

    outils = captures.first[:tools]
    assert_equal Hub.product!, outils.hub
    assert_not_includes outils.execute("search_recordings", { "query" => "Secret" }), "Catalunya"
    assert_equal Hub.product!, captures.first[:hub]
  end
end
