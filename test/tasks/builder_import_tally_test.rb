require "test_helper"
require "rake"

# ISC-1145 (#1182) — `bin/rails builder:import_tally`.
#
# Le banc joue la TÂCHE RAKE, pas seulement la classe : c'est la commande qui
# sera tapée dans le conteneur de production, et une tâche qui n'est jamais
# invoquée par un test est une tâche dont on découvre les fautes de frappe le
# soir du déploiement.
#
# Trois propriétés à prouver, dans cet ordre d'importance : il n'invente pas
# d'auteur, il est idempotent, il est silencieux.
class BuilderImportTallyTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  FIXTURE = "test/fixtures/files/tally_sample.json".freeze

  setup do
    @projet = Project.builder
    # L'auteur que l'export désigne par son IDENTIFIANT, avec un e-mail qui
    # concorde : c'est le chemin nominal.
    @eric = User.create!(id: 424_242, email_address: "eric@example.com", password: "password",
                         first_name: "Eric", last_name: "Renaux")
    Membership.find_or_create_by!(user: @eric, hub: hubs(:wallonie)) { |m| m.role = "member" }
    Rails.application.load_tasks unless Rake::Task.task_defined?("builder:import_tally")
  end

  def importer!
    tache = Rake::Task["builder:import_tally"]
    tache.reenable
    sortie, = capture_io { tache.invoke(FIXTURE) }
    sortie
  end

  test "trois retours entrent, attribués à leurs auteurs et à leur date ; le quatrième est sauté et NOMMÉ" do
    sortie = nil
    assert_difference -> { BuilderRequest.count }, 3 do
      sortie = importer!
    end

    assert_includes sortie, "3 demandes créées."
    assert_includes sortie, "1 sautée :"
    assert_includes sortie, "DDD444"
    assert_includes sortie, "fantome@example.com",
                    "une ligne sautée est NOMMÉE : sans son e-mail, personne ne saurait qui rattraper"

    # ── L'auteur, résolu de trois façons ─────────────────────────────────────
    # (a) par identifiant, e-mail concordant.
    assert_equal @eric, demande("AAA111").creator
    # (b) l'identifiant de l'export est PÉRIMÉ (999999 n'existe pas) : on
    #     retombe sur l'e-mail plutôt que d'attribuer au hasard.
    assert_equal users(:one), demande("BBB222").creator
    # (c) pas d'identifiant du tout, e-mail en majuscules.
    assert_equal users(:two), demande("CCC333").creator

    # ── Le type, tel que le formulaire le posait ─────────────────────────────
    assert_equal "bug", demande("AAA111").recordable.kind
    assert_equal "need", demande("BBB222").recordable.kind
    assert_equal "question", demande("CCC333").recordable.kind

    # ── La date d'ORIGINE, sur le recording ET sur le recordable ─────────────
    attendue = Time.zone.parse("2026-08-28T09:14:00Z")
    assert_in_delta attendue, demande("AAA111").created_at, 1
    assert_in_delta attendue, demande("AAA111").recordable.created_at, 1

    # ── Le contexte de la page, retrouvé depuis l'URL archivée ───────────────
    aaa = demande("AAA111").recordable
    assert_equal "https://app.semisto.org/projects/13/people", aaa.page_url
    assert_equal "projects/people#show", aaa.route
    assert_equal "Projets › Personnes › fiche", aaa.screen
    assert_equal hubs(:wallonie), aaa.origin_hub
    # Une URL qui ne mène plus nulle part ne fait pas perdre le retour.
    assert_nil demande("CCC333").recordable.route
    assert_equal "https://app.semisto.org/zzz-cet-ecran-n-existe-plus", demande("CCC333").recordable.page_url

    # ── Le titre, première ligne coupée au mot ───────────────────────────────
    assert_equal "Je veux changer les membres du projet et ce n'est pas possible.", demande("AAA111").title
    assert_operator demande("BBB222").title.length, :<=, BuilderTallyImport::TITRE_MAX
    assert demande("BBB222").title.start_with?("Sur la fiche projet")
    assert_not demande("BBB222").title.include?("coordonnées, tout ce qu'il faudrait"),
               "le titre est coupé, et coupé AU MOT"

    # ── Le corps, échappé et mis en paragraphes ──────────────────────────────
    corps = demande("CCC333").recordable.body.to_s
    assert_includes corps, "&lt;retirer&gt;", "un chevron du texte brut ne devient pas une balise"
    assert_equal 2, demande("AAA111").recordable.body.to_s.scan("<p>").size - 1,
                 "deux lignes → deux paragraphes, plus la mention de la capture"
    assert_includes demande("AAA111").recordable.body.to_s, "Une capture d'écran accompagnait ce retour"
    assert_not_includes demande("BBB222").recordable.body.to_s, "capture d'écran",
                        "la mention n'apparaît que là où il y en avait une"

    # ── L'auteur suit sa demande — sans être prévenu de quoi que ce soit ─────
    assert demande("AAA111").subscribed?(@eric)
  end

  test "rejouée, elle ne crée rien : l'idempotence est la propriété qui compte en production" do
    importer!
    sortie = nil
    assert_no_difference -> { BuilderRequest.count } do
      sortie = importer!
    end
    assert_includes sortie, "Aucune demande créée."
    assert_includes sortie, "3 déjà importées."
  end

  test "SILENCE : ni notification, ni job enfilé, ni activité datée d'aujourd'hui" do
    assert_no_difference -> { Notification.count } do
      assert_no_enqueued_jobs do
        importer!
      end
    end

    evenements = Event.where(target: BuilderRequest.where.not(tally_submission_id: nil).map(&:recording))
    assert_equal 3, evenements.count
    assert evenements.all? { |e| e.action == "created" }
    assert_operator evenements.maximum(:created_at), :<, 1.day.ago,
                    "un import qui date l'activité d'aujourd'hui remonte en tête du fil de tout le monde demain matin"

    # Et rien n'a été écrit dans les références : le mode `importing` coupe la
    # synchro, qui, elle, ne demande l'avis de personne.
    importees = BuilderRequest.where.not(tally_submission_id: nil).map(&:recording)
    assert_equal 0, RecordingReference.where(source_recording: importees).count
  end

  # Dépôt public : l'export Tally réel vit hors du dépôt (FICHIER=), plus de test sur sa présence.

  private

  def demande(identifiant)
    BuilderRequest.find_by!(tally_submission_id: identifiant).recording
  end
end
