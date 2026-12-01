require "test_helper"
require Rails.root.join("db/migrate/20260918060001_enable_time_tracking_on_design_projects")

# #1284 — LE CHANTIER NAÎT POINTABLE, ET LES CHANTIERS DÉJÀ NÉS SONT ALIGNÉS.
#
# Retour d'Eric Renaux, 2026-09-05 : « les jobs n'apparaissent pas dans la liste pour
# les time sheets ». Le tiroir de pointage ne propose que les projets dont
# `time_tracking_enabled` est vrai (#112, ISC-626) ; la colonne vaut `false` par
# défaut ; rien ne l'activait à la création d'un chantier DANS Terranova, alors que
# l'import legacy l'activait sur chacun de ceux qu'il créait. Même défaut, même forme
# et même remède que le QG (#1138).
class DesignTimeTrackingTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
  end

  def chantier!(**attrs)
    Project.create!({ hub: @hub, name: "Chantier", kind: "design", creator: @user }.merge(attrs))
  end

  # ── La naissance ───────────────────────────────────────────────────────────

  test "un chantier créé sans rien préciser naît pointable" do
    assert chantier!.time_tracking_enabled?, "un chantier doit pouvoir porter ses heures dès sa naissance"
  end

  test "un GABARIT de chantier ne naît PAS pointable" do
    gabarit = chantier!(name: "Gabarit design", is_template: true)
    assert_not gabarit.time_tracking_enabled?, "on ne pointe pas des heures sur un modèle de chantier"
  end

  # La borne qui distingue cette règle d'un défaut de colonne : l'API (#1138) laisse un
  # jeton admin poser le drapeau à la création. Un `false` explicite est une DÉCISION,
  # et l'avaler en silence est précisément ce que #1138 refuse.
  test "un false EXPLICITE gagne sur le défaut" do
    assert_not chantier!(time_tracking_enabled: false).time_tracking_enabled?
  end

  test "un true explicite passe tel quel — c'est ce que fait l'import legacy" do
    assert chantier!(time_tracking_enabled: true).time_tracking_enabled?
  end

  # Le défaut vaut à la NAISSANCE seulement (règle reprise mot pour mot de #1138) :
  # un admin qui coupe le suivi du temps garde sa décision, y compris après un
  # archivage/restauration du chantier.
  test "un chantier existant n'est jamais repointé par la règle de naissance" do
    projet = chantier!
    projet.update!(time_tracking_enabled: false)
    projet.update!(name: "Chantier renommé")

    assert_not projet.reload.time_tracking_enabled?, "la décision de l'admin survit à toute mise à jour"
  end

  # La règle est bornée au design : elle ne déplace pas le défaut des autres kinds,
  # explicitement hors périmètre de #1138 comme de celle-ci.
  test "les autres types de projet gardent le défaut false" do
    %w[circle academy].each do |kind|
      projet = Project.create!(hub: @hub, name: "Projet #{kind}", kind: kind, creator: @user)
      assert_not projet.time_tracking_enabled?, "#{kind} garde le défaut false"
    end
  end

  # ── Le rattrapage des chantiers déjà nés ───────────────────────────────────

  test "la passe active les chantiers éteints, et rien d'autre" do
    eteint   = chantier!(name: "Chantier éteint", time_tracking_enabled: false)
    allume   = chantier!(name: "Chantier allumé", time_tracking_enabled: true)
    gabarit  = chantier!(name: "Gabarit", is_template: true, time_tracking_enabled: false)
    ordinaire = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user,
                                time_tracking_enabled: false)

    EnableTimeTrackingOnDesignProjects.backfill!

    assert eteint.reload.time_tracking_enabled?, "le chantier qui ne l'avait pas devient pointable"
    assert allume.reload.time_tracking_enabled?, "celui qui l'avait le garde"
    assert_not gabarit.reload.time_tracking_enabled?, "un gabarit reste hors du pointage"
    assert_not ordinaire.reload.time_tracking_enabled?, "le défaut false reste le bon pour un projet ordinaire"
  end

  test "la passe est rejouable — la repasser ne change rien" do
    eteint = chantier!(name: "Chantier éteint", time_tracking_enabled: false)
    gabarit = chantier!(name: "Gabarit", is_template: true, time_tracking_enabled: false)

    3.times { EnableTimeTrackingOnDesignProjects.backfill! }

    assert eteint.reload.time_tracking_enabled?
    assert_not gabarit.reload.time_tracking_enabled?
  end
end
