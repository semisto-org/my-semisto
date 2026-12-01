require "test_helper"

# ISC-1178/1179 (#1186) — LA RÉOUVERTURE ET LES DEUX SENS DU RELAIS.
class BuilderReopenAndRelayJobsTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include BuilderGithubTestHelper

  setup do
    Hub.product!
    NovaBuilderVoice.ensure_skill!
    @auteur = users(:one)
    @recording = demande_simple(status: "delivered", creator: @auteur)
    @demande = @recording.recordable
    @demande.update_columns(github_issue_number: 4242, github_issue_url: "https://x/4242")
  end

  # ── ISC-1178 — un « non » rouvre le chantier ───────────────────────────────

  test "« Non, pas pour moi » enfile la réouverture de l'issue" do
    assert_enqueued_with(job: BuilderReopenJob, args: [ @demande.id ]) do
      @demande.reject_resolution!(by: @auteur, comment: "Ça ne marche toujours pas chez moi.")
    end
  end

  test "sans issue, un « non » n'enfile rien" do
    @demande.update_columns(github_issue_number: nil)
    assert_no_enqueued_jobs(only: BuilderReopenJob) do
      @demande.reject_resolution!(by: @auteur, comment: "Toujours pas.")
    end
  end

  test "la réouverture rouvre, cite l'auteur MOT POUR MOT, pose needs-info et retire done" do
    @demande.reject_resolution!(by: @auteur, comment: "Ça ne marche toujours pas chez moi.")
    faux = faux_github(issue_state: "closed")
    with_github(faux) { BuilderReopenJob.perform_now(@demande.id) }

    assert_equal 1, faux.appels_de(:reopen_issue).length
    commentaire = faux.appels_de(:comment_issue).first[:body]
    assert_includes commentaire, "Ça ne marche toujours pas chez moi."
    assert_includes commentaire, "Réouvert par"
    assert_equal [ "agent:needs-info" ], faux.etiquettes_posees
    assert_equal "agent:done", faux.appels_de(:remove_label).first[:label]
  end

  # Idempotence par LECTURE, pas par drapeau : un drapeau dit ce qu'on croit
  # avoir fait, ces deux lectures disent ce qui est.
  test "une issue déjà OUVERTE n'est pas rouverte, et le même commentaire n'est pas reposté" do
    @demande.reject_resolution!(by: @auteur, comment: "Toujours pas.")
    faux = faux_github(issue_state: "open")
    with_github(faux) { BuilderReopenJob.perform_now(@demande.id) }
    poste = faux.appels_de(:comment_issue).first[:body]

    faux.issue_comments_list = [ { "id" => 1, "body" => poste } ]
    with_github(faux) { BuilderReopenJob.perform_now(@demande.id) }

    assert_empty faux.appels_de(:reopen_issue)
    assert_equal 1, faux.appels_de(:comment_issue).length
  end

  test "un « non » sans commentaire le dit, plutôt que d'inventer une raison" do
    @demande.reject_resolution!(by: @auteur)
    faux = faux_github(issue_state: "closed")
    with_github(faux) { BuilderReopenJob.perform_now(@demande.id) }

    assert_includes faux.appels_de(:comment_issue).first[:body], "(sans commentaire)"
  end

  # ── ISC-1179 — la question de l'agent, traduite ────────────────────────────

  QUESTION = "L'équipe a une question pour avancer : de quelle semaine parles-tu exactement ? — Nova".freeze

  test "une question de l'agent est traduite et postée pour l'auteur" do
    with_github(faux_github) do
      with_nova([ QUESTION ]) do
        BuilderQuestionRelayJob.perform_now(@demande.id, 12, "The week index is off-by-one; which ISO week?")
      end
    end

    dernier = @recording.comments.where(creator_id: User.nova.id).order(:created_at).last
    assert_includes dernier.recordable.body.to_plain_text, "une question pour avancer"
    assert @demande.reload.question_en_attente?
  end

  # Beaucoup de commentaires d'agent n'appellent RIEN de l'auteur. Les relayer
  # apprendrait à la personne à ignorer ce que Nova lui écrit.
  test "un commentaire purement technique ne sort PAS : silence, et une note interne" do
    with_github(faux_github) do
      with_nova([ NovaBrain::SILENCE ]) do
        BuilderQuestionRelayJob.perform_now(@demande.id, 13, "La suite est rouge sur un défaut préexistant.")
      end
    end

    assert_equal 0, @recording.comments.where(creator_id: User.nova.id).count
    assert_includes @demande.reload.builder_notes.body.to_plain_text, "défaut préexistant"
    refute @demande.question_en_attente?
  end

  test "le même commentaire GitHub n'est relayé qu'une fois" do
    2.times do
      with_github(faux_github) do
        with_nova([ QUESTION ]) { BuilderQuestionRelayJob.perform_now(@demande.id, 12, "Which week?") }
      end
    end

    assert_equal 1, @recording.comments.where(creator_id: User.nova.id).count
  end

  # ── ISC-1179 — la réponse de l'auteur, mot pour mot ────────────────────────

  test "la réponse de l'auteur repart vers l'issue, MOT POUR MOT" do
    with_github(faux_github) do
      with_nova([ QUESTION ]) { BuilderQuestionRelayJob.perform_now(@demande.id, 12, "Which week?") }
    end

    commentaire = nil
    assert_enqueued_with(job: BuilderRelayJob) do
      commentaire = @recording.comment!(creator: @auteur, body: "<div>La 34, celle du 18 août.</div>")
    end

    faux = faux_github
    with_github(faux) { BuilderRelayJob.perform_now(@demande.id, commentaire.id) }

    poste = faux.appels_de(:comment_issue).first[:body]
    assert_includes poste, "La 34, celle du 18 août."
    assert_includes poste, "Réponse de"
    refute @demande.reload.question_en_attente?, "la question n'attend plus"
  end

  test "sans question en attente, un commentaire n'enfile aucun relais" do
    assert_no_enqueued_jobs(only: BuilderRelayJob) do
      @recording.comment!(creator: @auteur, body: "<div>Juste une remarque.</div>")
    end
  end

  # La traduction de Nova ne doit pas repartir vers GitHub comme si c'était la
  # réponse de quelqu'un.
  test "un commentaire de Nova n'enfile aucun relais" do
    with_github(faux_github) do
      with_nova([ QUESTION ]) { BuilderQuestionRelayJob.perform_now(@demande.id, 12, "Which week?") }
    end

    assert_no_enqueued_jobs(only: BuilderRelayJob) do
      @recording.comment!(creator: User.nova, summon: false, body: "<div>Une précision.</div>")
    end
  end

  # ── ISC-1179 — le bouton, et rien d'autre ──────────────────────────────────

  test "« Relancer la fabrication » retire needs-info et blocked, pose ready" do
    faux = faux_github
    with_github(faux) { BuilderResumeJob.perform_now(@demande.id, batisseur.id) }

    assert_equal %w[agent:needs-info agent:blocked], faux.appels_de(:remove_label).map { |a| a[:label] }
    assert_equal [ "agent:ready" ], faux.etiquettes_posees
    assert_includes faux.appels_de(:comment_issue).first[:body], "Relancé par"
  end
end
