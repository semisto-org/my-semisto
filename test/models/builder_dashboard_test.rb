require "test_helper"

# ISC-1164 (#1184) — LE TABLEAU DE BORD, SUR DES FIXTURES DATÉES.
#
# Les médianes sont le seul endroit de cette tranche où un chiffre peut être
# FAUX sans que rien ne casse : une moyenne à la place d'une médiane, une fenêtre
# mal bornée, un commentaire de membre compté comme une réponse d'équipe — tout
# cela rend un nombre plausible. D'où des dates posées à la main, et des valeurs
# attendues calculées de tête.
class BuilderDashboardTest < ActiveSupport::TestCase
  setup do
    @projet = Project.builder
    @auteur = users(:one)
    @membre = users(:two)
    @batisseur = User.create!(email_address: "batisseur-tableau@example.com", password: "password",
                              first_name: "Bea")
    InterfaceGrant.create!(user: @batisseur, interface: "builder", hub: nil)
    @scope = Recording.where(bucket_id: @projet.id, recordable_type: "BuilderRequest")
  end

  test "les sept statuts sont TOUS rendus, dans l'ordre du graphe, même à zéro" do
    composer!(statut: "new")
    composer!(statut: "planned")
    composer!(statut: "planned")

    comptes = tableau.counts_by_status
    assert_equal BuilderRequest::STATUSES, comptes.keys,
      "l'ordre vient du graphe, pas d'un GROUP BY alphabétique"
    assert_equal 1, comptes["new"]
    assert_equal 2, comptes["planned"]
    assert_equal 0, comptes["delivered"], "un statut vide vaut zéro, il ne disparaît pas"
    assert_equal 3, tableau.total
  end

  test "les nouvelles se comptent sur 7 et 30 jours, et pas au-delà" do
    composer!(cree_il_y_a: 2.days)
    composer!(cree_il_y_a: 20.days)
    composer!(cree_il_y_a: 100.days)

    assert_equal 1, tableau.new_last_7_days
    assert_equal 2, tableau.new_last_30_days
  end

  test "la médiane de première réponse ne compte QUE les réponses de l'équipe" do
    # Trois demandes répondues à 2 h, 4 h et 10 h → médiane 4 h.
    [ 2, 4, 10 ].each { |heures| demande_repondue!(dans: heures.hours) }
    # Une quatrième où seul un MEMBRE a commenté : elle ne compte pas — la
    # question posée est « combien de temps l'équipe met-elle à répondre ».
    muette = composer!(cree_il_y_a: 3.days)
    commenter!(muette, par: @membre, quand: muette.created_at + 10.minutes)

    assert_in_delta 4.hours, tableau.median_first_response, 1
  end

  test "la médiane de livraison se calcule sur delivered_at, effectif PAIR compris" do
    # 2 et 4 jours → médiane 3 jours (moyenne des deux valeurs centrales).
    [ 2, 4 ].each do |jours|
      demande = composer!(statut: "delivered", cree_il_y_a: 10.days)
      # Des heures, pas des jours : `+ 2.days` garde l'heure murale et traverse
      # le passage à l'heure d'hiver (fin octobre) en 49 h au lieu de 48.
      demande.recordable.update_columns(delivered_at: demande.created_at + (jours * 24).hours)
    end

    assert_in_delta 3.days, tableau.median_delivery, 1
  end

  test "une médiane sans échantillon vaut nil — l'écran affiche « — », pas zéro" do
    composer!

    assert_nil tableau.median_first_response
    assert_nil tableau.median_delivery
  end

  test "les tops sont bornés à 5 et ne regardent que la fenêtre de 90 jours" do
    3.times { composer!(ecran: "Academy › Activités") }
    composer!(ecran: "Projets › fiche")
    # Hors fenêtre : elle ne doit pas gonfler le top.
    2.times { composer!(ecran: "Projets › fiche", cree_il_y_a: 200.days) }

    tops = tableau.top_screens
    assert_equal [ "Academy › Activités", 3 ], tops.first
    assert_equal [ "Projets › fiche", 1 ], tops.second
  end

  test "le top des étiquettes lit la jointure du hub produit" do
    demande = composer!
    demande.recordable.tag!("mobile", by: @batisseur)
    autre = composer!
    autre.recordable.tag!("mobile, calendrier", by: @batisseur)

    assert_equal [ [ "mobile", 2 ], [ "calendrier", 1 ] ], tableau.top_tags
  end

  test "« sans réponse » compte EXACTEMENT ce que le filtre de la lentille montre" do
    composer!
    repondue = composer!
    commenter!(repondue, par: @batisseur, quand: Time.current)

    assert_equal 1, tableau.unanswered
  end

  # ── ISC-1181 (#1186) — LA FABRICATION, EN TROIS CHIFFRES ──────────────────

  test "les trois compteurs de fabrication comptent ce qu'ils nomment" do
    partie = composer!(statut: "planned")
    partie.recordable.update_columns(github_issue_number: 10)
    chantier = composer!(statut: "in_progress")
    chantier.recordable.update_columns(github_issue_number: 11)
    livree = composer!(statut: "delivered")
    livree.recordable.update_columns(github_issue_number: 12, delivered_at: Time.current)
    # Livrée le mois dernier : elle a bien une issue, mais elle ne compte pas
    # dans « ce mois-ci » — c'est le chiffre qu'on cite en réunion.
    vieille = composer!(statut: "delivered", cree_il_y_a: 40.days)
    vieille.recordable.update_columns(github_issue_number: 13, delivered_at: 40.days.ago)
    composer! # sans issue : elle ne compte nulle part ici

    assert_equal 4, tableau.with_issue
    assert_equal 1, tableau.in_fabrication
    assert_equal 1, tableau.delivered_this_month
  end

  private

  def tableau = BuilderDashboard.new(scope: @scope)

  def composer!(statut: "new", cree_il_y_a: 1.day, ecran: nil, kind: "bug")
    recording = Recording.compose!(bucket: @projet, creator: @auteur,
                                   recordable: BuilderRequest.new(kind: kind, screen: ecran),
                                   title: "Demande #{SecureRandom.hex(3)}")
    # `update_columns` : une date de création posée à la main est une DONNÉE de
    # banc, pas une écriture applicative — passer par `update!` réveillerait les
    # callbacks de la spine pour rien.
    recording.update_columns(created_at: cree_il_y_a.ago)
    recording.recordable.update_columns(status: statut, created_at: cree_il_y_a.ago)
    recording.reload
  end

  def demande_repondue!(dans:)
    demande = composer!(cree_il_y_a: 5.days)
    commenter!(demande, par: @batisseur, quand: demande.created_at + dans)
    demande
  end

  def commenter!(recording, par:, quand:)
    commentaire = recording.comment!(creator: par, body: "<div>On regarde.</div>")
    commentaire.update_columns(created_at: quand)
    commentaire
  end
end
