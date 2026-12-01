require "test_helper"

# Phase 9.4 — sous-importeurs legacy du volet PORTAIL branchés dans AcademyImporter :
# covoiturage → Participant, documents → TrainingDocument (recordable), feedback
# signé « crée si absent » (unicité séance×contact), et exposition multi-hub (ISC-211).
# Lignes legacy SYNTHÉTIQUES inline (aucune base legacy).
class LegacyPortalImportTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @creator = users(:one) # admin de wallonie ET catalunya (fixtures memberships)
  end

  def academy(hub = @hub) = Legacy::AcademyImporter.new(hub: hub, creator: @creator)
  def training_rows(id: 1, title: "Design de jardin-forêt") = [ { id: id, title: title } ]
  def registration_row(overrides = {}) = { id: 10, training_id: 1, contact_name: "Léa Martin", contact_email: "lea@example.org" }.merge(overrides)

  # --- 1. Covoiturage → Participant -----------------------------------------

  test "covoiturage : enrichit le Participant importé (carpooling + départ)" do
    academy.run(
      trainings: training_rows,
      registrations: [ registration_row(carpooling: "offering", departure_city: "Yvoir", departure_postal_code: "5530", departure_country: "BE") ]
    )
    participant = LegacyRef.for("academy_training_registrations", 10).new_record
    assert_equal "offering", participant.carpooling
    assert_equal "Yvoir", participant.departure_city
    assert_equal "5530", participant.departure_postal_code
    assert_equal "BE", participant.departure_country
  end

  test "covoiturage : idempotent et ne remplace pas un choix édité par le membre" do
    args = { trainings: training_rows, registrations: [ registration_row(carpooling: "offering") ] }
    academy.run(**args)
    participant = LegacyRef.for("academy_training_registrations", 10).new_record
    participant.update!(carpooling: "seeking") # édition portail

    report = academy.run(**args)
    assert_equal "seeking", participant.reload.carpooling # non écrasé
    assert_equal 0, report[:carpooling][:enriched]
  end

  test "covoiturage : inscription pas encore importée → unresolved puis réparé au rejeu" do
    report = academy.run(registrations: [ registration_row(training_id: 999, carpooling: "offering") ])
    assert_equal 1, report[:carpooling][:unresolved]

    academy.run(trainings: training_rows(id: 999), registrations: [ registration_row(training_id: 999, carpooling: "offering") ])
    assert_equal "offering", LegacyRef.for("academy_training_registrations", 10).new_record.carpooling
  end

  # --- 2. Documents → TrainingDocument (recordable) -------------------------

  test "document : recordable dans le bucket de l'activité, session liée via LegacyRef" do
    academy.run(
      trainings: training_rows,
      sessions: [ { id: 5, training_id: 1, start_date: Date.new(2026, 6, 1), topic: "Module 1" } ],
      documents: [ { id: 100, training_id: 1, session_id: 5, name: "Support.pdf", uploaded_by: "trainer", uploaded_at: Time.utc(2026, 5, 1) } ]
    )
    project = LegacyRef.for("academy_trainings", 1).new_record
    doc = LegacyRef.for("academy_training_documents", 100).new_record

    assert_equal "Support.pdf", doc.name
    assert_equal "trainer", doc.uploaded_by
    assert_equal project, doc.recording.bucket
    assert_equal LegacyRef.for("academy_training_sessions", 5).new_record, doc.schedule_entry
    assert_includes MySemisto::ActivityDocuments.for(project), doc # exposé sur la fiche
  end

  test "document : url externe consignée (pas de colonne cible), métadonnées créées" do
    Legacy::Academy::TrainingImporter.new(hub: @hub, creator: @creator).run(training_rows)
    imp = Legacy::Academy::TrainingDocumentImporter.new(hub: @hub, creator: @creator)
    imp.run([ { id: 101, training_id: 1, url: "https://drive.example/x/rapport.pdf?dl=1" } ])

    doc = LegacyRef.for("academy_training_documents", 101).new_record
    assert_equal "rapport.pdf", doc.name # fallback : nom de fichier de l'url
    assert_equal [ { id: 101, url: "https://drive.example/x/rapport.pdf?dl=1" } ], imp.external_url_documents
  end

  test "document : nom et uploaded_at par défaut quand absents" do
    Legacy::Academy::TrainingImporter.new(hub: @hub, creator: @creator).run(training_rows)
    Legacy::Academy::TrainingDocumentImporter.new(hub: @hub, creator: @creator).run([ { id: 102, training_id: 1 } ])
    doc = LegacyRef.for("academy_training_documents", 102).new_record
    assert_equal "Document", doc.name
    assert_not_nil doc.uploaded_at
  end

  test "document : formation absente → différé (loggé) + réparé au rejeu" do
    imp = Legacy::Academy::TrainingDocumentImporter.new(hub: @hub, creator: @creator)
    assert_no_difference -> { TrainingDocument.count } do
      imp.run([ { id: 100, training_id: 999, name: "X" } ])
    end
    assert_equal 1, LegacyUnresolvedRef.where(from_table: "academy_training_documents").count
    assert_nil LegacyRef.for("academy_training_documents", 100)
  end

  test "document : rejeu × 2 = zéro doublon" do
    args = { trainings: training_rows, documents: [ { id: 100, training_id: 1, name: "X", uploaded_at: Time.utc(2026, 5, 1) } ] }
    academy.run(**args)
    assert_no_difference [ -> { TrainingDocument.count }, -> { Recording.count }, -> { LegacyRef.count } ] do
      report = academy.run(**args)
      assert_equal 0, report[:documents][:created]
    end
  end

  # --- 3. Feedback signé : « crée si absent » (unicité séance×contact) -------

  test "feedback : réutilise l'avis portail existant au lieu de créer un doublon" do
    academy.run(trainings: training_rows, sessions: [ { id: 5, training_id: 1, start_date: Date.new(2026, 6, 1), topic: "Module 1" } ])
    entry = LegacyRef.for("academy_training_sessions", 5).new_record
    contact = @hub.contacts.create!(kind: "person", email: "lea@example.org", first_name: "Léa")
    LegacyRef.link!("contacts", 77, contact)

    existing = SessionFeedback.new(schedule_entry: entry, rating: 4, comment: "Avis portail", would_recommend: true, contact: contact)
    Recording.compose!(bucket: entry.recording.bucket, creator: @creator, parent: entry.recording, recordable: existing, title: "Retour portail")

    assert_no_difference -> { SessionFeedback.count } do
      Legacy::Academy::SessionFeedbackImporter.new(hub: @hub, creator: @creator)
        .run([ { id: 900, session_id: 5, contact_id: 77, rating: 5, comment: "Avis legacy", would_recommend: false } ])
    end
    assert_equal existing, LegacyRef.for("academy_session_feedbacks", 900).new_record # réutilisé
    assert_equal "Avis portail", existing.reload.comment # prod vivante non écrasée
  end

  # --- 4. Exposition multi-hub (ISC-211) ------------------------------------

  test "un membre inscrit voit les documents importés sur sa fiche portail" do
    member = Member.create!(email: "lea@example.org", name: "Léa", locale: "fr")
    academy.run(
      trainings: training_rows,
      registrations: [ registration_row ],
      documents: [ { id: 100, training_id: 1, name: "Doc", uploaded_at: Time.utc(2026, 5, 1) } ]
    )
    project = LegacyRef.for("academy_trainings", 1).new_record
    doc = LegacyRef.for("academy_training_documents", 100).new_record

    assert_not_nil MySemisto::AccessibleActivities.for(member).find(project.id)
    assert_includes MySemisto::ActivityDocuments.for(project), doc
  end

  test "ISC-211 : un membre inscrit dans deux hubs voit les documents des deux" do
    member = Member.create!(email: "lea@example.org", name: "Léa", locale: "fr")

    academy(hubs(:wallonie)).run(
      trainings: training_rows(id: 1, title: "Jardin-forêt W"),
      registrations: [ registration_row(id: 10, training_id: 1) ],
      documents: [ { id: 100, training_id: 1, name: "Doc W", uploaded_at: Time.utc(2026, 5, 1) } ]
    )
    academy(hubs(:catalunya)).run(
      trainings: training_rows(id: 2, title: "Jardin-forêt C"),
      registrations: [ registration_row(id: 20, training_id: 2) ],
      documents: [ { id: 200, training_id: 2, name: "Doc C", uploaded_at: Time.utc(2026, 5, 2) } ]
    )

    project_w = LegacyRef.for("academy_trainings", 1).new_record
    project_c = LegacyRef.for("academy_trainings", 2).new_record
    accessible = MySemisto::AccessibleActivities.for(member).all
    assert_includes accessible, project_w
    assert_includes accessible, project_c

    assert_includes MySemisto::ActivityDocuments.for(project_w), LegacyRef.for("academy_training_documents", 100).new_record
    assert_includes MySemisto::ActivityDocuments.for(project_c), LegacyRef.for("academy_training_documents", 200).new_record
  end
end
