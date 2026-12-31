require "test_helper"

# 2026-08-20 — la réparation des 402 lignes d'heures attribuées à tort au créateur
# de l'import. Elle ne rejoue PAS l'import (qui exigerait un dump de l'ancienne
# base, absent du conteneur de prod) : elle relit le marqueur, qui porte déjà
# l'identifiant legacy.
class Legacy::TimesheetReattributionTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @creator = users(:one)
    @project = Project.create!(hub: @hub, name: "Chapelle Musicale", kind: "circle", creator: @creator)
  end

  def make_member!(nom, email, avec_compte: true)
    membre = Member.create!(name: nom, email: email, locale: "fr")
    membre.promote_to_user!(password: "mot-de-passe-costaud") if avec_compte
    membre
  end

  # Une heure importée en fallback : attribuée au créateur, identifiant tracé en
  # tête de description, et le titre du recording porte l'identifiant legacy.
  def marked_hour!(identifiant, hours: 4.0, suite: nil)
    Recording.compose!(
      bucket: @project, creator: @creator,
      recordable: Timesheet.new(user: @creator, worked_on: Date.new(2024, 6, 1), hours: hours,
                                billable: true,
                                description: [ "[Membre legacy non rattaché : #{identifiant}]", suite ].compact.join("\n\n")),
      title: "#{identifiant} — #{hours} h"
    ).recordable
  end

  test "à blanc par défaut : rien n'est écrit, mais le compte est rendu" do
    louise = make_member!("Louise Lefebvre", "l.lefebvre@exemple.org")
    ts = marked_hour!("9f1e2d3c-dd8e-413e-a34a-1138c8a0b97e")

    result = Legacy::TimesheetReattribution.new(
      email_overrides: { "9f1e2d3c-dd8e-413e-a34a-1138c8a0b97e" => "l.lefebvre@exemple.org" }
    ).run

    assert_equal 1, result.reattribuees.values.sum
    assert_equal @creator, ts.reload.user, "à blanc : la donnée n'a pas bougé"
    assert_match(/Membre legacy non rattaché/, ts.description)
    assert louise.user.present?
  end

  test "UUID opaque arbitré par email : ré-attribué, marqueur retiré, titre réparé" do
    louise = make_member!("Louise Lefebvre", "l.lefebvre@exemple.org")
    ts = marked_hour!("9f1e2d3c-dd8e-413e-a34a-1138c8a0b97e", suite: "Relevé terrain")

    Legacy::TimesheetReattribution.new(
      email_overrides: { "9f1e2d3c-dd8e-413e-a34a-1138c8a0b97e" => "l.lefebvre@exemple.org" }, dry_run: false
    ).run

    ts.reload
    assert_equal louise.user, ts.user
    assert_equal "Relevé terrain", ts.description
    assert_equal "#{louise.user.full_name} — 4.0 h", ts.recording.title # #1063 — registre : nom complet
  end

  test "forme « Nom / id » (structurel) : l'identifiant est retrouvé dans le segment" do
    durieux = make_member!("Julie Durieux", "j.durieux@exemple.org")
    make_member!("Julie Charles", "julie.charles@example.org", avec_compte: false) # rend « julie » ambigu
    ts = marked_hour!("Julie / julie")

    Legacy::TimesheetReattribution.new(
      email_overrides: { "julie" => "j.durieux@exemple.org" }, dry_run: false
    ).run

    assert_equal durieux.user, ts.reload.user
  end

  # LE PIÈGE : sans arbitrage, « arnaud » ne trouve QU'UN candidat — le mauvais.
  # Une ré-attribution silencieuse vers la mauvaise personne serait pire que le
  # fallback visible qu'elle remplace.
  test "l'arbitrage explicite l'emporte sur un rapprochement de nom unique mais faux" do
    girardin = make_member!("Arnaud Girardin", "a.girardin@exemple.org")
    leroux = make_member!("Arnaud Leroux", "a_leroux@exemple.org")
    ts = marked_hour!("Arnaud / arnaud")

    Legacy::TimesheetReattribution.new(
      email_overrides: { "arnaud" => "a.girardin@exemple.org" }, dry_run: false
    ).run

    assert_equal girardin.user, ts.reload.user
    assert_not_equal leroux.user, ts.user
  end

  test "identifiant non résolu : la ligne reste intacte et se compte" do
    ts = marked_hour!("3e2f1a0b-57a2-44d8-a5b4-995b8e46477b")

    result = Legacy::TimesheetReattribution.new(email_overrides: {}, dry_run: false).run

    assert_equal 1, result.unresolved["3e2f1a0b-57a2-44d8-a5b4-995b8e46477b"]
    assert_equal @creator, ts.reload.user
    assert_match(/Membre legacy non rattaché/, ts.description)
  end

  # Un membre résolu SANS compte Terranova ne peut pas recevoir d'heures : la
  # chaîne finit sur `member.user`. C'est pourquoi les comptes se créent AVANT.
  test "membre sans compte : non résolu, rien n'est écrit" do
    make_member!("Coralie Morelle", "morellecarine@exemple.org", avec_compte: false)
    ts = marked_hour!("morelle-coralie")

    result = Legacy::TimesheetReattribution.new(
      email_overrides: { "morelle-coralie" => "morellecarine@exemple.org" }, dry_run: false
    ).run

    assert_equal 1, result.unresolved.values.sum
    assert_equal @creator, ts.reload.user
  end

  test "idempotente : un second passage ne trouve plus rien à guérir" do
    make_member!("Salomé Moreels", "s.moreels@exemple.org")
    marked_hour!("7a6b5c4d-4998-4a7f-ad8e-8281b0001dbb")
    map = { "7a6b5c4d-4998-4a7f-ad8e-8281b0001dbb" => "s.moreels@exemple.org" }

    Legacy::TimesheetReattribution.new(email_overrides: map, dry_run: false).run
    second = Legacy::TimesheetReattribution.new(email_overrides: map, dry_run: false).run

    assert_equal 0, second.examinees
  end

  # Une ligne jetée garde son marqueur pour toujours : sans cette exclusion, elle
  # se compterait éternellement en « non résolue » et le rapport annoncerait du
  # travail restant là où il n'y en a plus.
  test "les lignes à la corbeille sortent du scan" do
    ts = marked_hour!("5d4c3b2a-7137-4471-a02c-dc756e46665d")
    ts.recording.trash!

    result = Legacy::TimesheetReattribution.new(email_overrides: {}, dry_run: false).run

    assert_equal 0, result.examinees
    assert_empty result.unresolved
  end

  test "une ligne jetée n'est pas guérie même quand son identifiant résout" do
    make_member!("Salomé Moreels", "s.moreels@exemple.org")
    ts = marked_hour!("7a6b5c4d-4998-4a7f-ad8e-8281b0001dbb")
    ts.recording.trash!

    Legacy::TimesheetReattribution.new(
      email_overrides: { "7a6b5c4d-4998-4a7f-ad8e-8281b0001dbb" => "s.moreels@exemple.org" }, dry_run: false
    ).run

    assert_equal @creator, ts.reload.user, "une ligne en corbeille reste telle quelle"
    assert_match(/Membre legacy non rattaché/, ts.description)
  end

  test "rapprochement par nom seul : un candidat unique guérit sans arbitrage" do
    eric = make_member!("Eric Renaux", "e.renaux@exemple.org")
    ts = marked_hour!("Eric Renaux / eric-renaux")

    Legacy::TimesheetReattribution.new(email_overrides: {}, dry_run: false).run

    assert_equal eric.user, ts.reload.user
  end
end
