require "test_helper"

# ISC-1176/1177 (#1186) — LE MOT DE LIVRAISON ET SES CAPTURES.
class BuilderDeliveryJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include BuilderGithubTestHelper

  MOT = "C'est bon, la semaine 34 s'affiche à nouveau sur ton téléphone. " \
        "Va dans le calendrier, tu la verras entre la 33 et la 35.\n" \
        "C'est réglé pour toi ? Dis-le-moi avec les boutons sous ce message.\n— Nova".freeze

  # Les deux formes émises par `pr-screenshot.sh` : `raw/` (dépôt public) et
  # `blob/` (dépôt privé — c'est la nôtre). Les deux mènent au même chemin.
  CORPS_DE_PR = <<~MD.freeze
    ## Ce que fait la PR
    Rétablit l'affichage de la semaine 34.

    ## NON testé
    Rien contre le vrai calendrier Google.

    ## 📸 Aperçu
    📸 [Desktop](https://github.com/semisto-org/terranova-2026/blob/agent-screenshots/screenshots/20260916-desktop.png)
    ![Mobile](https://github.com/semisto-org/terranova-2026/raw/agent-screenshots/screenshots/20260916-mobile.png)
  MD

  # Un VRAI PNG (1 x 1), pas huit octets de signature : les Nouveautés rendent
  # ces pièces jointes par une variante ActiveStorage, et vips refuse net un
  # fichier tronqué (« pngload: end of stream »). La fixture du dépôt fait foi.
  PNG = File.binread(Rails.root.join("test/fixtures/files/avatar.png")).freeze

  setup do
    Hub.product!
    NovaBuilderVoice.ensure_skill!
    @recording = demande_simple(status: "in_progress")
    @demande = @recording.recordable
    @demande.update_columns(github_issue_number: 4242, github_issue_url: "https://x/4242")
  end

  def captures_disponibles
    { "screenshots/20260916-desktop.png" => PNG, "screenshots/20260916-mobile.png" => PNG }
  end

  def livrer(faux, reponses = [ MOT ], revision: "deadbeef", pr: 99)
    avec_revision(revision) do
      with_github(faux) { with_nova(reponses) { BuilderDeliveryJob.perform_now(@demande.id, pr) } }
    end
    @demande.reload
  end

  def commentaire_de_livraison = @demande.delivery_comment&.recordable&.body

  # `body.attachables` et non `embeds` : le premier suit l'ORDRE DU DOCUMENT
  # (c'est justement ce qu'on veut prouver), le second est un jeu de pièces
  # jointes ActiveStorage dont l'ordre n'est garanti par rien.
  def pieces_jointes = commentaire_de_livraison.body.attachables

  # ── Le mot ─────────────────────────────────────────────────────────────────

  test "la demande passe à Livré, avec le mot de Nova dans le fil et la révision qui tourne" do
    faux = faux_github(pulls: [ faux_pr(body: CORPS_DE_PR) ], contents: captures_disponibles)
    livrer(faux)

    assert_equal "delivered", @demande.status
    assert_equal "deadbeef", @demande.delivered_revision
    assert_equal 99, @demande.github_pr_number
    assert_includes commentaire_de_livraison.to_plain_text, "la semaine 34 s'affiche"
    assert_includes commentaire_de_livraison.to_plain_text, "C'est réglé pour toi ?"
  end

  test "le modèle, l'effort et la tâche sont ceux de la livraison" do
    captures = []
    faux = faux_github(pulls: [ faux_pr(body: CORPS_DE_PR) ], contents: captures_disponibles)
    with_github(faux) { with_nova([ MOT ], captures) { BuilderDeliveryJob.perform_now(@demande.id, 99) } }

    assert_equal :drafting, captures.first[:model]
    assert_equal "medium", captures.first[:effort]
    assert_equal "delivery", captures.first[:task]
    # Les sections utiles de la PR sont TRADUITES, jamais recopiées — « NON
    # testé » en fait partie à dessein : ce qui n'a pas été éprouvé est
    # exactement ce qu'on doit éviter de promettre.
    assert_includes captures.first[:prompt], "Rétablit l'affichage"
    assert_includes captures.first[:prompt], "Rien contre le vrai calendrier"
  end

  test "l'issue GitHub apprend que c'est annoncé" do
    faux = faux_github(pulls: [ faux_pr(body: CORPS_DE_PR) ], contents: captures_disponibles)
    livrer(faux)

    echo = faux.appels_de(:comment_issue).first
    assert_equal 4242, echo[:number]
    assert_includes echo[:body], "Livré et annoncé dans le Builder"
  end

  # Le lexique interdit s'applique au mot de livraison comme à l'accueil : une
  # personne qui lit « déploiement » et « migration » n'apprend rien.
  test "du jargon fait régénérer une fois, puis tomber sur le repli" do
    faux = faux_github(pulls: [ faux_pr(body: CORPS_DE_PR) ], contents: captures_disponibles)
    jargon = "On a poussé la migration et le déploiement est passé. — Nova"
    livrer(faux, [ jargon, jargon ])

    assert_includes commentaire_de_livraison.to_plain_text, NovaBuilderVoice::LIVRAISON_FALLBACK
    assert_includes @demande.builder_notes.body.to_plain_text, "repli"
  end

  test "une panne de Nova livre quand même, avec le repli" do
    faux = faux_github(pulls: [ faux_pr(body: CORPS_DE_PR) ], contents: captures_disponibles)
    livrer(faux, [ I18n.t("nova.failure.generic") ])

    assert_equal "delivered", @demande.status
    assert_includes commentaire_de_livraison.to_plain_text, NovaBuilderVoice::LIVRAISON_FALLBACK
  end

  # ── Les captures ───────────────────────────────────────────────────────────

  test "les deux captures rejoignent le mot, dans l'ORDRE des liens de la PR" do
    faux = faux_github(pulls: [ faux_pr(body: CORPS_DE_PR) ], contents: captures_disponibles)
    livrer(faux)

    pieces = pieces_jointes
    assert_equal 2, pieces.length
    assert_equal %w[image/png image/png], pieces.map(&:content_type)
    assert_equal %w[20260916-desktop.png 20260916-mobile.png], pieces.map { |b| b.filename.to_s }
    # Le dépôt est PRIVÉ : un lien GitHub dans le commentaire mènerait à une
    # page d'erreur pour la personne à qui l'on s'adresse.
    refute_includes commentaire_de_livraison.body.to_html, "github.com"
  end

  test "un lien MORT est sauté, les autres passent" do
    faux = faux_github(pulls: [ faux_pr(body: CORPS_DE_PR) ],
                       contents: { "screenshots/20260916-mobile.png" => PNG })
    livrer(faux)

    assert_equal 1, pieces_jointes.length
    assert_equal "20260916-mobile.png", pieces_jointes.first.filename.to_s
  end

  test "une PR sans lien de capture donne un mot SANS image, et sans erreur" do
    faux = faux_github(pulls: [ faux_pr(body: "## Ce que fait la PR\nRien à montrer.") ])
    livrer(faux)

    assert_equal "delivered", @demande.status
    assert_empty pieces_jointes
  end

  test "une capture trop lourde est sautée" do
    faux = faux_github(pulls: [ faux_pr(body: CORPS_DE_PR) ],
                       contents: { "screenshots/20260916-desktop.png" => "x" * (BuilderDeliveryJob::MAX_OCTETS + 1),
                                   "screenshots/20260916-mobile.png" => PNG })
    livrer(faux)

    assert_equal 1, pieces_jointes.length
  end

  test "au-delà de six liens, seuls les six premiers sont rapatriés" do
    chemins = (1..8).map { |i| "screenshots/shot-#{i}.png" }
    corps = chemins.map { |c| "![x](https://github.com/o/r/raw/agent-screenshots/#{c})" }.join("\n")
    faux = faux_github(pulls: [ faux_pr(body: corps) ], contents: chemins.index_with { PNG })
    livrer(faux)

    assert_equal BuilderDeliveryJob::MAX_CAPTURES, pieces_jointes.length
  end

  # ── Les gardes ─────────────────────────────────────────────────────────────

  test "une demande DÉJÀ livrée n'est pas livrée deux fois" do
    @demande.update_column(:status, "delivered")
    faux = faux_github(pulls: [ faux_pr(body: CORPS_DE_PR) ])
    livrer(faux)

    assert_empty faux.appels_de(:pull)
  end

  # Le graphe exige `planned → in_progress → delivered` : une PR fusionnée sur
  # une demande restée « Planifié » doit franchir les deux pas, sinon la
  # livraison échouerait et la personne n'apprendrait jamais rien.
  test "depuis Planifié, la livraison franchit les DEUX pas" do
    @demande.update_column(:status, "planned")
    faux = faux_github(pulls: [ faux_pr(body: CORPS_DE_PR) ], contents: captures_disponibles)
    livrer(faux)

    assert_equal "delivered", @demande.status
    assert_equal %w[in_progress delivered], @demande.status_history.last(2).map { |e| e.details["to"] }
  end
end
