require "test_helper"

# Phase 9.4 (ISC-229) — Legacy::ContactProfileImporter : facette PORTAIL d'un
# contact legacy → Member. Lignes legacy SYNTHÉTIQUES inline (aucune base legacy).
class LegacyContactProfileImporterTest < ActiveSupport::TestCase
  def importer = Legacy::ContactProfileImporter.new

  def profile_row(overrides = {})
    {
      id: 1, email: "lea@example.org", name: "Léa Martin",
      bio: "Formatrice greffe", city: "Yvoir", phone: "+32 470 00 00 00",
      expertise: [ "greffe", "design" ], latitude: 50.328, longitude: 4.878,
      linkedin_url: "https://linkedin.com/in/lea", visible_in_directory: true
    }.merge(overrides)
  end

  def member_for(id) = LegacyRef.for("contact_profiles", id)&.new_record

  # --- 1. Création depuis un contact à profil portail -----------------------

  test "crée un Member (résolu par email) avec les champs de profil" do
    report = importer.run([ profile_row ])
    member = member_for(1)

    assert_equal "lea@example.org", member.email
    assert_equal "Léa Martin", member.name
    assert_equal "<p>Formatrice greffe</p>", member.bio
    assert_equal "Yvoir", member.city
    assert_equal "+32 470 00 00 00", member.phone
    assert_equal [ "greffe", "design" ], member.expertise
    assert_in_delta 50.328, member.latitude.to_f, 1e-6
    assert_in_delta 4.878, member.longitude.to_f, 1e-6
    assert_equal "https://linkedin.com/in/lea", member.linkedin_url
    assert member.visible_in_directory
    assert_equal 1, report.created
  end

  # Durcissement (UrlWeb) : un LinkedIn en texte libre ne fait pas tomber le
  # profil ; il est laissé de côté, le reste s'importe.
  test "un LinkedIn en texte libre est laissé de côté, le profil s'importe" do
    report = importer.run([ profile_row(linkedin_url: "sur LinkedIn, Léa M.") ])
    member = member_for(1)
    assert_equal 1, report.created
    assert_equal "Yvoir", member.city
    assert_equal "", member.linkedin_url.to_s
  end

  # Bug Michael 2026-07-10 : l'extraction brute livre le jsonb legacy en TEXTE —
  # l'expertise arrivait comme UNE chaîne « ["Design", …] » = un seul tag dans
  # l'annuaire. L'invariant Member#expertise= doit décoder à l'assignation.
  test "une expertise livrée en chaîne JSON (extraction brute) devient un vrai tableau" do
    importer.run([ profile_row(expertise: '["Design", "Permaculture", "Forêt comestible"]') ])
    assert_equal [ "Design", "Permaculture", "Forêt comestible" ], member_for(1).expertise
  end

  test "une expertise '[]' stringifiée devient un tableau vide" do
    importer.run([ profile_row(expertise: "[]") ])
    assert_equal [], member_for(1).expertise
  end

  test "namespace LegacyRef dédié (contact_profiles), disjoint de contacts" do
    importer.run([ profile_row ])
    assert_not_nil LegacyRef.for("contact_profiles", 1)
    assert_nil LegacyRef.for("contacts", 1) # jamais le namespace du CRM
  end

  # --- 2. Filtrage : seuls les contacts AVEC profil portail -----------------

  test "ignore un contact sans profil portail (aucun champ, non visible)" do
    report = importer.run([ { id: 2, email: "x@example.org", name: "X", visible_in_directory: false } ])
    assert_nil member_for(2)
    assert_equal 1, report.skipped
  end

  test "ignore un contact sans email (Member l'exige) même avec profil" do
    report = importer.run([ { id: 3, bio: "Asso", visible_in_directory: true } ])
    assert_equal 1, report.skipped
    assert_equal 0, report.created
  end

  test "visible_in_directory seul suffit à qualifier un profil portail" do
    importer.run([ { id: 4, email: "vd@example.org", name: "VD", visible_in_directory: true } ])
    assert member_for(4).visible_in_directory
  end

  # --- 3. Fusion par email : Member préexistant -----------------------------

  test "réutilise un Member existant (même email) sans le dupliquer" do
    existing = Member.create!(email: "lea@example.org", name: "Léa", locale: "fr")
    assert_no_difference -> { Member.count } do
      importer.run([ profile_row ])
    end
    assert_equal existing, member_for(1)
  end

  test "premier import = copie franche : écrase une valeur 2026 par la valeur legacy présente" do
    Member.create!(email: "lea@example.org", city: "Namur", locale: "fr")
    importer.run([ profile_row(city: "Yvoir") ])
    assert_equal "Yvoir", member_for(1).city # copie franche au 1er import
  end

  test "une valeur legacy VIDE n'écrase jamais une valeur 2026 présente" do
    Member.create!(email: "lea@example.org", city: "Namur", locale: "fr")
    importer.run([ profile_row(city: "") ]) # bio reste présent → profil qualifié
    member = member_for(1)
    assert_equal "Namur", member.city # non écrasée par le vide legacy
    assert_equal "<p>Formatrice greffe</p>", member.bio
  end

  test "colonnes legacy sans cible sur Member (region/address) ignorées sans erreur" do
    assert_nothing_raised do
      importer.run([ profile_row(region: "Namur", address: "Rue X 1") ])
    end
    assert_not_nil member_for(1)
  end

  # --- 4. Rejeu : remplit les trous, ne réécrit pas un profil édité ---------

  test "rejeu = remplit seulement les trous, sans écraser un champ édité" do
    importer.run([ profile_row ])
    member = member_for(1)
    member.update!(city: "Dinant", bio: "") # le membre édite / vide un champ

    Legacy::ContactProfileImporter.new.run([ profile_row(city: "Yvoir", bio: "Nouvelle bio") ])
    member.reload
    assert_equal "Dinant", member.city       # édition préservée (pas d'écrasement au rejeu)
    assert_equal "<p>Nouvelle bio</p>", member.bio   # trou comblé
  end

  test "rejeu × 2 = zéro doublon, zéro enrich spurious" do
    importer.run([ profile_row ])
    assert_no_difference [ -> { Member.count }, -> { LegacyRef.count } ] do
      report = Legacy::ContactProfileImporter.new.run([ profile_row ])
      assert_equal 0, report.created
      assert_equal 0, report.enriched
      assert_equal 1, report.unchanged
    end
  end
end
