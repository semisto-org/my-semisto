require "test_helper"

# M.1b — SOCLE TRANSVERSAL d'import legacy. Épingle les invariants qui ne sont PAS
# propres à un domaine mais garantis par la base (Legacy::Importer) :
#   • préservation des timestamps legacy (created_at/updated_at ≠ heure du run) ;
#   • transfert du contenu ActionText (corps riche) SANS que le `touch: true`
#     d'ActionText ne réécrive updated_at à la sauvegarde ;
#   • transplantation du password_digest bcrypt (le login legacy survit à la bascule).
# Les binaires transversaux (avatars, documents) sont épinglés dans
# attachment_importer_test / upload_files_importer_test.
class LegacySocleTransversalTest < ActiveSupport::TestCase
  setup { @hub = hubs(:wallonie) }

  LEGACY_CREATED = Time.zone.parse("2021-04-15 09:12:00")
  LEGACY_UPDATED = Time.zone.parse("2022-11-30 17:45:00")

  # --- Timestamps : à la création, created_at ET updated_at legacy survivent ---

  test "un importeur de base préserve created_at ET updated_at legacy à la création" do
    Legacy::ContactImporter.new(hub: @hub).run([
      { id: 1, contact_type: "person", name: "Ancien Contact", email: "vieux@example.org",
        created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }
    ])
    contact = LegacyRef.for("contacts", 1).new_record
    assert_equal LEGACY_CREATED, contact.created_at
    assert_equal LEGACY_UPDATED, contact.updated_at # pas l'heure du run
  end

  test "le rejeu (prod vivante fait foi) ne réécrit pas les timestamps de l'existant" do
    importer = Legacy::ContactImporter.new(hub: @hub)
    importer.run([ { id: 2, contact_type: "person", name: "Contact", email: "c@example.org",
                     created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED } ])
    contact = LegacyRef.for("contacts", 2).new_record
    contact.update_columns(updated_at: Time.zone.parse("2026-01-01 00:00:00")) # édition prod 2026

    Legacy::ContactImporter.new(hub: @hub).run([
      { id: 2, contact_type: "person", name: "Contact", email: "c@example.org",
        created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }
    ])
    assert_equal Time.zone.parse("2026-01-01 00:00:00"), contact.reload.updated_at # non réécrit
  end

  # --- ActionText : corps riche porté + updated_at NON réécrit par le touch -----

  test "le corps ActionText legacy est porté et le touch d'ActionText n'écrase pas updated_at" do
    Legacy::ContactImporter.new(hub: @hub).run([
      { id: 3, contact_type: "person", name: "Note Riche", email: "note@example.org",
        notes: "Ligne 1\nLigne 2", created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }
    ])
    contact = LegacyRef.for("contacts", 3).new_record
    assert contact.notes.body.present?, "le corps ActionText doit être présent"
    html = contact.notes.body.to_html
    assert_includes html, "Ligne 1"
    assert_includes html, "Ligne 2" # les retours à la ligne survivent (rich_body → <br>)
    # ActionText sauve la RichText avec `touch: true` sur le Contact : sans le restamp
    # de la base (update_columns après save), updated_at deviendrait l'heure du run.
    assert_equal LEGACY_UPDATED, contact.updated_at
    assert_equal LEGACY_CREATED, contact.created_at
  end

  test "un corps déjà HTML (TipTap legacy) passe tel quel, sans double échappement" do
    Legacy::ContactImporter.new(hub: @hub).run([
      { id: 4, contact_type: "person", name: "Html", email: "html@example.org",
        notes: "<p>Déjà <strong>riche</strong></p>" }
    ])
    contact = LegacyRef.for("contacts", 4).new_record
    assert_includes contact.notes.body.to_html, "<strong>riche</strong>"
  end

  # --- Mots de passe : digest bcrypt legacy transplanté, login préservé ---------

  test "le password_digest bcrypt legacy est transplanté tel quel : le login survit à la bascule" do
    digest = BCrypt::Password.create("mot-de-passe-legacy").to_s
    Legacy::MemberImporter.new(default_hub: @hub).run([
      { id: 1, email: "login@example.org", first_name: "Log", last_name: "In",
        member_kind: "human", password_digest: digest, roles: [], lab_ids: [] }
    ])
    user = User.find_by(email_address: "login@example.org")
    assert_not_nil user
    assert_equal digest, user.password_digest # aucun re-hash (bcrypt → bcrypt)
    assert user.authenticate("mot-de-passe-legacy") # le mot de passe d'origine fonctionne
  end
end
