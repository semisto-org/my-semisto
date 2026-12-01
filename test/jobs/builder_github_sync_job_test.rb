require "test_helper"

# ISC-1175/1179 (#1186) — LA SYNC HORAIRE, LES CINQ CAS.
class BuilderGithubSyncJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include BuilderGithubTestHelper

  setup do
    Hub.product!
    NovaBuilderVoice.ensure_skill!
    @recording = demande_simple(status: "planned")
    @demande = @recording.recordable
    @demande.update_columns(github_issue_number: 4242, github_issue_url: "https://x/4242")
  end

  def synchroniser(faux, revision: nil)
    avec_github_configure do
      avec_revision(revision) { with_github(faux) { BuilderGithubSyncJob.perform_now } }
    end
    @demande.reload
  end

  # ── (a) En cours ───────────────────────────────────────────────────────────

  test "l'étiquette agent:in-progress passe la demande En cours" do
    synchroniser(faux_github(labels: [ "agent:in-progress" ]))

    assert_equal "in_progress", @demande.status
    assert @demande.github_synced_at.present?
  end

  # L'autre signal : un humain qui travaille sans poser d'étiquette. La PR
  # ouverte suffit, et son numéro est retenu.
  test "une PR OUVERTE qui référence l'issue passe la demande En cours et retient son numéro" do
    synchroniser(faux_github(pulls: [ faux_pr(number: 77, state: "open", merged: false) ]))

    assert_equal "in_progress", @demande.status
    assert_equal 77, @demande.github_pr_number
  end

  # ── (b) Livré, seulement quand c'est déployé ───────────────────────────────

  test "issue fermée + PR fusionnée + révision qui CONTIENT la fusion → livraison enfilée" do
    faux = faux_github(issue_state: "closed", labels: [ "agent:done" ],
                       pulls: [ faux_pr(number: 99, sha: "abc123") ], compare_status: "ahead")

    assert_enqueued_with(job: BuilderDeliveryJob, args: [ @demande.id, 99 ]) do
      synchroniser(faux, revision: "deadbeef")
    end
    assert_equal "abc123", faux.appels_de(:compare).first[:base]
    assert_equal "deadbeef", faux.appels_de(:compare).first[:head]
  end

  # LA décision de la tranche : une PR fusionnée n'est pas en ligne. Annoncer
  # « Livré » à quelqu'un qui va regarder et ne rien voir apprend à ne plus
  # croire les notifications.
  test "fusionnée mais PAS déployée : rien n'est livré" do
    faux = faux_github(issue_state: "closed", pulls: [ faux_pr(sha: "abc123") ], compare_status: "behind")

    assert_no_enqueued_jobs(only: BuilderDeliveryJob) { synchroniser(faux, revision: "deadbeef") }
    # La PR est fermée, pas ouverte, et aucune étiquette ne dit « en cours » :
    # rien ne bouge non plus côté statut. C'est voulu — la demande n'a pas
    # d'information neuve à donner tant que la fusion n'est pas en ligne.
    assert_equal "planned", @demande.status
  end

  # `SOURCE_COMMIT` nul en local et en test : le défaut du doute est le silence.
  test "révision inconnue : on ne livre JAMAIS par défaut" do
    faux = faux_github(issue_state: "closed", pulls: [ faux_pr(sha: "abc123") ], compare_status: "identical")

    assert_no_enqueued_jobs(only: BuilderDeliveryJob) { synchroniser(faux, revision: nil) }
    assert_empty faux.appels_de(:compare), "on ne demande même pas la comparaison"
  end

  # ── L'idempotence ──────────────────────────────────────────────────────────

  test "un second passage sans changement ne bouge RIEN" do
    faux = faux_github(labels: [ "agent:in-progress" ])
    synchroniser(faux)
    avant_statut = @demande.status
    avant_commentaires = @recording.comments.count
    avant_evenements = @recording.events.count

    synchroniser(faux)

    assert_equal avant_statut, @demande.status
    assert_equal avant_commentaires, @recording.comments.count
    assert_equal avant_evenements, @recording.events.count
  end

  test "une demande LIVRÉE n'est plus suivie" do
    @demande.update_column(:status, "delivered")
    faux = faux_github(issue_state: "closed", pulls: [ faux_pr ], compare_status: "identical")

    synchroniser(faux, revision: "deadbeef")
    assert_empty faux.appels_de(:issue)
  end

  # ── (c) Les questions de l'agent ───────────────────────────────────────────

  test "agent:needs-info avec un commentaire neuf enfile le relais de la question" do
    faux = faux_github(labels: [ "agent:needs-info" ],
                       issue_comments: [ { "id" => 12, "body" => "Quelle semaine exactement ?" } ])

    assert_enqueued_with(job: BuilderQuestionRelayJob) { synchroniser(faux) }
  end

  test "agent:blocked sans aucun commentaire n'enfile rien" do
    faux = faux_github(labels: [ "agent:blocked" ], issue_comments: [])

    assert_no_enqueued_jobs(only: BuilderQuestionRelayJob) { synchroniser(faux) }
  end

  # ── La configuration ───────────────────────────────────────────────────────

  test "sans jeton, la sync ne lit RIEN" do
    faux = faux_github(labels: [ "agent:in-progress" ])
    ancien = ENV.delete("BUILDER_GITHUB_TOKEN")
    with_github(faux) { BuilderGithubSyncJob.perform_now }

    assert_empty faux.appels
    assert_equal "planned", @demande.reload.status
  ensure
    ENV["BUILDER_GITHUB_TOKEN"] = ancien if ancien
  end

  # ── Les échecs ─────────────────────────────────────────────────────────────

  test "une erreur GitHub sur une demande laisse une ligne et n'arrête pas la passe" do
    faux = faux_github(labels: [ "agent:in-progress" ])
    faux.define_singleton_method(:issue) { |_n| raise GithubClient::Error.new("GitHub 422 sur GET /x", status: 422) }

    assert_nothing_raised { synchroniser(faux) }
    assert_includes @demande.builder_notes.body.to_plain_text, "échec du suivi"
  end
end
