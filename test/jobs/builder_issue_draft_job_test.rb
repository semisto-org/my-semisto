require "test_helper"

# ISC-1174/1181 (#1186) — PLANIFIÉ → L'ISSUE, SANS RÉSEAU.
class BuilderIssueDraftJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include BuilderGithubTestHelper

  ISSUE_COMPLETE = <<~MD.freeze
    ## Contexte / problème
    « Je ne vois pas la semaine 34 », dit Marie.

    ## Critères d'acceptation
    - [ ] La semaine 34 s'affiche.

    ## Périmètre (in / out)
    **In :** l'affichage. **Out :** la synchronisation.

    ## Zones de code concernées
    `app/views/calendario/weeks/_week.html.erb`

    ## Stratégie de test
    Un banc système.

    ## Definition of Done
    Suite verte.
  MD

  setup do
    Hub.product!
    NovaBuilderVoice.ensure_skill!
    @recording = demande_simple(status: "planned")
    @demande = @recording.recordable
  end

  def jouer(faux, reponse = "TITRE: Afficher la semaine 34\n\n#{ISSUE_COMPLETE}", **options)
    with_github(faux) do
      with_nova([ reponse ]) { BuilderIssueDraftJob.perform_now(@demande.id, **options) }
    end
    @demande.reload
  end

  # ── L'enfilage ─────────────────────────────────────────────────────────────

  # « Planifié » EST le déclencheur : c'est ce qui remplace le quart d'heure
  # qu'un humain passait à rédiger l'issue à la main.
  test "passer une demande à Planifié enfile la rédaction" do
    recording = demande_simple
    assert_enqueued_with(job: BuilderIssueDraftJob) do
      recording.recordable.transition!(to: "planned", by: batisseur)
    end
  end

  test "un aller-retour Planifié → À l'étude → Planifié n'enfile pas une SECONDE issue" do
    @demande.update_columns(github_issue_number: 7, github_issue_url: "https://x/7")
    @demande.transition!(to: "considering", by: batisseur)
    assert_no_enqueued_jobs(only: BuilderIssueDraftJob) do
      @demande.reload.transition!(to: "planned", by: batisseur)
    end
  end

  # ── Le chemin nominal ──────────────────────────────────────────────────────

  test "l'issue est créée avec agent:ready, ses champs posés, l'auteur prévenu" do
    faux = faux_github(contents: { "CLAUDE.md" => "Toujours Hotwire." })
    jouer(faux)

    creation = faux.appels_de(:create_issue).first
    assert_equal [ "source:builder", "agent:ready" ], creation[:labels]
    assert_equal "Afficher la semaine 34 (Builder ##{@demande.id})", creation[:title]
    assert_includes creation[:body], "Critères d'acceptation"
    # Le pied : l'agent nocturne n'a QUE l'issue, et sans lui il ne peut pas
    # remonter à la personne qui a demandé.
    assert_includes creation[:body], "Demande d'origine"
    assert_includes creation[:body], @recording.creator.full_name

    assert_equal 4242, @demande.github_issue_number
    assert_includes @demande.github_issue_url, "/issues/4242"

    commentaire = @recording.comments.where(creator_id: User.nova.id).last
    assert_includes commentaire.recordable.body.to_plain_text, "C'est planifié"
    assert @recording.events.exists?(action: BuilderRequest::EVENT_ISSUE_OPENED)
  end

  # ── La porte de complétude ─────────────────────────────────────────────────

  # L'issue EST créée même incomplète : ne pas la créer perdrait le travail de
  # rédaction et laisserait la demande sans trace. C'est l'ÉTIQUETTE qui change
  # — `agent:needs-info`, que le moteur nocturne saute.
  test "une issue incomplète part en agent:needs-info, et les bâtisseurs l'apprennent" do
    faux = faux_github
    jouer(faux, "TITRE: Trop court\n\n## Contexte / problème\nRien d'autre.")

    assert_equal [ "source:builder", "agent:needs-info" ], faux.appels_de(:create_issue).first[:labels]
    notes = @demande.builder_notes.body.to_plain_text
    assert_includes notes, "issue incomplète"
    assert_includes notes, "Critères d'acceptation"
  end

  # ── L'idempotence ──────────────────────────────────────────────────────────

  test "une demande qui a DÉJÀ une issue ne paie même pas une rédaction" do
    @demande.update_columns(github_issue_number: 7, github_issue_url: "https://x/7")
    faux = faux_github
    captures = []
    with_github(faux) { with_nova([ "…" ], captures) { BuilderIssueDraftJob.perform_now(@demande.id) } }

    assert_empty captures, "Nova n'a pas été appelée"
    assert_empty faux.appels_de(:create_issue)
  end

  test "une demande qui n'est pas planifiée ne déclenche rien" do
    autre = demande_simple.recordable
    faux = faux_github
    with_github(faux) { with_nova([ "…" ]) { BuilderIssueDraftJob.perform_now(autre.id) } }

    assert_empty faux.appels_de(:create_issue)
  end

  # Le verrou est ce qui compte : une issue créée deux fois est un dégât qu'on
  # ne défait pas proprement — deux PR feraient le même travail.
  test "deux passages consécutifs ne créent qu'UNE issue" do
    faux = faux_github
    2.times { jouer(faux) }

    assert_equal 1, faux.appels_de(:create_issue).length
  end

  # ── Les échecs ─────────────────────────────────────────────────────────────

  test "un refus du modèle ne crée AUCUNE issue et laisse une ligne datée" do
    faux = faux_github
    with_github(faux) do
      with_nova([ ->(_) { raise NovaBrain::Refused, "deux refus" } ]) do
        BuilderIssueDraftJob.perform_now(@demande.id)
      end
    end

    assert_empty faux.appels_de(:create_issue)
    assert_nil @demande.reload.github_issue_number
    assert_includes @demande.builder_notes.body.to_plain_text, "rédaction abandonnée"
  end

  test "une panne d'API de Nova ne crée AUCUNE issue" do
    faux = faux_github
    jouer(faux, I18n.t("nova.failure.generic"))

    assert_empty faux.appels_de(:create_issue)
    assert_nil @demande.github_issue_number
  end

  # ISC-1173 — GitHub non configuré n'est pas une panne : une ligne dans les
  # journaux, et rien d'autre. Le développement local doit continuer de tourner.
  test "GitHub non configuré laisse la demande intacte, sans lever" do
    with_nova([ "TITRE: T\n\n#{ISSUE_COMPLETE}" ]) do
      with_github(GithubClient.new(repo: "o/r", token: nil)) do
        assert_nothing_raised { BuilderIssueDraftJob.perform_now(@demande.id) }
      end
    end

    assert_nil @demande.reload.github_issue_number
  end

  # ── Le mode brouillon ──────────────────────────────────────────────────────

  # Le mode qui sert à JUGER la qualité d'une rédaction avant de brancher la
  # boucle : le vrai modèle, le vrai dépôt, et rien de créé sur GitHub.
  test "en mode brouillon, rien n'est créé sur GitHub" do
    faux = faux_github
    jouer(faux, "TITRE: T\n\n#{ISSUE_COMPLETE}", dry_run: true)

    assert_empty faux.appels_de(:create_issue)
    assert_nil @demande.github_issue_number
  end
end
