require "test_helper"

# Phase 6b.4 — Legacy::AcademyImporter + sous-importeurs Legacy::Academy::*.
# Données legacy SYNTHÉTIQUES inline (pas de fixtures dédiées) : chaque `row`
# imite une ligne pré-jointe de l'ancienne app. Le hub cible est hubs(:wallonie)
# (a un admin fixture users(:one) → Recording attribuable, comme contact_test).
class LegacyAcademyImporterTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @creator = users(:one)
  end

  def importer = Legacy::AcademyImporter.new(hub: @hub, creator: @creator)

  # --- Lignes legacy synthétiques ------------------------------------------

  def training_row(overrides = {}) = { id: 1, title: "Design de jardin-forêt" }.merge(overrides)
  def category_row(overrides = {}) = { id: 1, training_id: 1, label: "Tarif plein", price: 250.0, max_spots: 12 }.merge(overrides)
  def session_row(overrides = {})  = { id: 1, training_id: 1, start_date: Date.new(2026, 6, 1), end_date: Date.new(2026, 6, 3), topic: "Module 1" }.merge(overrides)
  def registration_row(overrides = {}) = { id: 1, training_id: 1, contact_name: "Léa Martin", contact_email: "lea@example.org" }.merge(overrides)
  def attendance_row(overrides = {}) = { id: 1, registration_id: 1, session_id: 1, status: "present" }.merge(overrides)
  def feedback_row(overrides = {})  = { id: 1, session_id: 1, rating: 5, comment: "Super séance, très concret.", would_recommend: true }.merge(overrides)
  def location_row(overrides = {}) = { id: 1, name: "Ferme des 4 Sources", address: "Rue du Bois 1, Yvoir", description: "Grange + verger" }.merge(overrides)
  def type_row(overrides = {}) = { id: 1, name: "Stage d'initiation", description: "Deux jours", color: "#22C55E" }.merge(overrides)
  def holiday_row(overrides = {}) = { id: 1, date: Date.new(2026, 4, 6) }.merge(overrides)

  def project_for(training_id) = LegacyRef.for("academy_trainings", training_id)&.new_record

  # --- Epic #355 P6 : l'import n'ouvre PLUS l'accès My Semisto ---------------
  # Le gate est l'adhésion ASBL (MemberEnrollment) ; une inscription Academy
  # importée ne crée ni Member ni adhésion (l'adhésion naît de l'opt-in P4).

  test "P6 — une inscription Academy importée ne crée ni Member ni adhésion, idempotent" do
    assert_nil Member.find_by(email: "lea@example.org")

    assert_no_difference [ "Member.count", "MemberEnrollment.count" ] do
      importer.run(trainings: [ training_row ], registrations: [ registration_row ])
    end
    assert_nil Member.find_by(email: "lea@example.org"),
      "l'import ne résout/crée plus de Member — le gate My Semisto est l'adhésion (P6)"

    # Rejeu : toujours aucun Member/adhésion, et pas de doublon de participant.
    assert_no_difference [ "Member.count", "MemberEnrollment.count" ] do
      importer.run(trainings: [ training_row ], registrations: [ registration_row ])
    end
  end

  test "P6 — l'import n'enrôle personne dans l'ASBL (pas d'activation en masse)" do
    control = Member.create!(email: "sans-participation@example.org", name: "Control", locale: "fr")

    importer.run(trainings: [ training_row ], registrations: [ registration_row ])

    assert_not control.reload.asbl_member?, "un membre existant reste hors ASBL"
    assert Participant.joins(:contact).exists?(contacts: { email: "lea@example.org" }),
      "la participation est bien importée (sans ouvrir d'accès portail)"
  end

  # --- 1. Chaîne complète : création + chaînage via LegacyRef ---------------

  test "importe la chaîne complète et la chaîne via LegacyRef" do
    importer.run(
      trainings: [ training_row ], categories: [ category_row ], sessions: [ session_row ],
      registrations: [ registration_row ], attendances: [ attendance_row ], feedbacks: [ feedback_row ]
    )

    # training → Project (kind: academy) dans le hub, avec ses outils.
    project = project_for(1)
    assert_equal "academy", project.kind
    assert_equal "Design de jardin-forêt", project.name
    assert_equal @hub, project.hub
    assert project.tools.exists?(kind: "participant_list")
    assert project.tools.exists?(kind: "schedule")

    # participant_category → ParticipantCategory dans le participant_list du projet.
    category = LegacyRef.for("academy_participant_categories", 1).new_record
    assert_equal "Tarif plein", category.label
    assert_equal 25_000, category.price_cents
    assert_equal 12, category.quota
    assert_equal project, category.recording.bucket
    assert_equal "ParticipantList", category.recording.parent.recordable_type # parent = racine de l'outil

    # training_session → ScheduleEntry dans le schedule du projet.
    entry = LegacyRef.for("academy_training_sessions", 1).new_record
    assert_equal Date.new(2026, 6, 1), entry.starts_at.to_date
    assert_equal Date.new(2026, 6, 3), entry.ends_at.to_date
    assert entry.all_day
    assert_equal "Module 1", entry.recording.title
    assert_equal project, entry.recording.bucket

    # training_registration → Participant (+ Contact fusionné par email) dans le list.
    participant = LegacyRef.for("academy_training_registrations", 1).new_record
    assert_equal "lea@example.org", participant.contact.email
    assert_equal "Léa", participant.contact.first_name
    assert_equal "registered", participant.status
    assert_equal project, participant.recording.bucket

    # training_attendance → Attendance liant Participant ↔ ScheduleEntry.
    attendance = LegacyRef.for("academy_training_attendances", 1).new_record
    assert_equal participant, attendance.participant
    assert_equal entry, attendance.schedule_entry
    assert attendance.present

    # session_feedback → SessionFeedback (recordable) rattaché à la séance notée.
    feedback = LegacyRef.for("academy_session_feedbacks", 1).new_record
    assert_equal 5, feedback.rating
    assert_equal "Super séance, très concret.", feedback.comment
    assert feedback.would_recommend
    assert_equal entry, feedback.schedule_entry
    assert_equal project, feedback.recording.bucket             # project-scopé via le bucket
    assert_equal entry.recording, feedback.recording.parent     # parent = le Recording de la séance
    assert_nil feedback.contact                                 # auteur non fourni ici (opt., Phase 9)
  end

  test "categories et participants partagent la MÊME racine participant_list" do
    importer.run(trainings: [ training_row ], categories: [ category_row ], registrations: [ registration_row ])
    category = LegacyRef.for("academy_participant_categories", 1).new_record
    participant = LegacyRef.for("academy_training_registrations", 1).new_record
    assert_equal category.recording.parent, participant.recording.parent
    assert_equal "ParticipantList", category.recording.parent.recordable_type
  end

  # --- 2. Idempotence : rejeu × 2 = zéro doublon ----------------------------

  test "rejeu × 2 = zéro doublon sur toute la chaîne" do
    args = {
      trainings: [ training_row ], categories: [ category_row ], sessions: [ session_row ],
      registrations: [ registration_row ], attendances: [ attendance_row ], feedbacks: [ feedback_row ]
    }
    importer.run(**args) # 1er passage : crée tout

    assert_no_difference [ -> { Project.count }, -> { ParticipantCategory.count },
                           -> { ScheduleEntry.count }, -> { Participant.count },
                           -> { Attendance.count }, -> { SessionFeedback.count }, -> { Contact.count },
                           -> { Recording.count }, -> { Tool.count }, -> { LegacyRef.count } ] do
      report = importer.run(**args)
      assert_equal 0, report.values.sum { |r| r[:created] }
    end
  end

  test "le rejeu marque tout inchangé, aucune enrichissement spurious" do
    args = {
      trainings: [ training_row ], categories: [ category_row ], sessions: [ session_row ],
      registrations: [ registration_row ], attendances: [ attendance_row ], feedbacks: [ feedback_row ]
    }
    importer.run(**args)
    report = importer.run(**args)
    assert_equal 0, report.values.sum { |r| r[:enriched] }
    # Les 6 tables cœur ont été jouées ; locations/types restent à 0.
    %i[trainings categories sessions registrations attendances feedbacks].each do |k|
      assert_equal 1, report[k][:unchanged], k
    end
  end

  # --- 3. Fusion par email participant ↔ contact ----------------------------

  test "fusion par email : réutilise un Contact existant du hub sans le dupliquer" do
    existing = @hub.contacts.create!(kind: "person", email: "lea@example.org", first_name: "Léa", last_name: "Existante")
    importer.run(trainings: [ training_row ], registrations: [ registration_row ])

    assert_equal existing, LegacyRef.for("academy_training_registrations", 1).new_record.contact
    assert_equal "Existante", existing.reload.last_name # jamais écrasé par le nom du registration
  end

  test "fusion par LegacyRef contacts : réutilise le Contact CRM déjà importé" do
    crm_contact = @hub.contacts.create!(kind: "person", email: "crm@example.org", first_name: "CRM")
    LegacyRef.link!("contacts", 77, crm_contact)
    importer.run(trainings: [ training_row ], registrations: [ registration_row(contact_id: 77, contact_email: "autre@example.org") ])

    assert_equal crm_contact, LegacyRef.for("academy_training_registrations", 1).new_record.contact
  end

  test "sans contact connu, crée un Contact personne depuis nom et email" do
    assert_difference -> { @hub.contacts.count } => 1 do
      importer.run(trainings: [ training_row ], registrations: [ registration_row(contact_name: "Noé Dupont", contact_email: "noe@example.org") ])
    end
    contact = LegacyRef.for("academy_training_registrations", 1).new_record.contact
    assert_equal [ "Noé", "Dupont", "noe@example.org", "person" ], [ contact.first_name, contact.last_name, contact.email, contact.kind ]
  end

  # #704 — l'invariant de spine (« une personne ne s'inscrit qu'une fois à une
  # liste ») s'applique AUSSI à l'import : les écritures legacy passent par le
  # modèle, précisément pour hériter des invariants (ISC-226). Un doublon
  # historique — le défaut de l'ancienne app — n'est donc pas rejoué à
  # l'identique : il est refusé et JOURNALISÉ (`report.skipped` + `report.errors`),
  # jamais perdu en silence. La fusion par email reste celle d'avant : un seul
  # Contact pour les deux lignes.
  test "deux inscriptions au même email partagent un Contact ; le doublon est refusé et journalisé" do
    report = importer.run(
      trainings: [ training_row ],
      registrations: [ registration_row(id: 1), registration_row(id: 2, contact_name: "Léa M.") ]
    )

    assert_equal 1, Participant.count, "la seconde inscription est refusée par l'invariant de spine"
    assert_equal 1, @hub.contacts.people.where(email: "lea@example.org").count, "fusion par email inchangée"

    registrations = report[:registrations]
    assert_equal 1, registrations[:created]
    assert_equal 1, registrations[:skipped]
    assert_match(/déjà inscrite/, registrations[:errors].sole[:error],
      "le motif du refus est lisible dans le rapport d'import")
    assert_nil LegacyRef.for("academy_training_registrations", 2), "aucun LegacyRef posé → la ligne reste rejouable"
  end

  # --- 4. FK non résolue → différé (loggé) + healing au rejeu ---------------

  test "catégorie/séance/inscription sur une formation absente → différées et loggées" do
    imp = importer
    assert_no_difference [ -> { ParticipantCategory.count }, -> { ScheduleEntry.count }, -> { Participant.count } ] do
      imp.run(
        categories: [ category_row(training_id: 999) ],
        sessions: [ session_row(training_id: 999) ],
        registrations: [ registration_row(training_id: 999) ]
      )
    end
    assert_equal 3, LegacyUnresolvedRef.where(target_table: "academy_trainings", target_legacy_id: "999").count
    assert_nil LegacyRef.for("academy_participant_categories", 1) # aucun LegacyRef posé → rejouable
  end

  test "healing : importer la formation puis rejouer résout les enfants différés" do
    # 1er run : enfants différés (formation absente).
    importer.run(categories: [ category_row ], sessions: [ session_row ], registrations: [ registration_row ])
    assert_nil LegacyRef.for("academy_participant_categories", 1)

    # La formation arrive, puis on rejoue toute la chaîne → les enfants se créent.
    importer.run(
      trainings: [ training_row ], categories: [ category_row ],
      sessions: [ session_row ], registrations: [ registration_row ]
    )
    assert_not_nil LegacyRef.for("academy_participant_categories", 1)&.new_record
    assert_not_nil LegacyRef.for("academy_training_sessions", 1)&.new_record
    assert_not_nil LegacyRef.for("academy_training_registrations", 1)&.new_record
  end

  test "présence dont la séance/inscription manque → différée puis réparée au rejeu" do
    # Formation + participant + attendance, mais séance ABSENTE : attendance différée.
    imp = importer
    assert_no_difference -> { Attendance.count } do
      imp.run(trainings: [ training_row ], registrations: [ registration_row ], attendances: [ attendance_row ])
    end
    assert_equal 1, LegacyUnresolvedRef.where(from_table: "academy_training_attendances").count

    # La séance arrive, on rejoue → l'attendance se crée et chaîne les deux bouts.
    importer.run(trainings: [ training_row ], registrations: [ registration_row ], sessions: [ session_row ], attendances: [ attendance_row ])
    attendance = LegacyRef.for("academy_training_attendances", 1)&.new_record
    assert_not_nil attendance
    assert_equal LegacyRef.for("academy_training_registrations", 1).new_record, attendance.participant
    assert_equal LegacyRef.for("academy_training_sessions", 1).new_record, attendance.schedule_entry
  end

  # --- 5. Rapport agrégé -----------------------------------------------------

  test "le récap agrège un Report par table" do
    report = importer.run(
      trainings: [ training_row ], categories: [ category_row ], sessions: [ session_row ],
      registrations: [ registration_row ], attendances: [ attendance_row ], feedbacks: [ feedback_row ]
    )
    assert_equal %i[locations types holidays trainings categories sessions registrations attendances carpooling feedbacks documents packs registration_packs].sort, report.keys.sort
    # Les 6 tables cœur sont créées ; locations/types non fournies ici → 0 créé.
    assert(%i[trainings categories sessions registrations attendances feedbacks].all? { |k| report[k][:created] == 1 })
    assert_equal "academy_trainings", report[:trainings][:table]
  end

  # --- 6. Référentiels hub-scopés : training_location + training_type ---------

  test "importe les référentiels lieux/types dans le hub (non recordables)" do
    importer.run(locations: [ location_row ], types: [ type_row ])

    location = LegacyRef.for("academy_training_locations", 1).new_record
    assert_equal "Ferme des 4 Sources", location.name
    assert_equal "Rue du Bois 1, Yvoir", location.address
    assert_equal "Grange + verger", location.description
    assert_equal @hub, location.hub
    assert_not TrainingLocation.ancestors.include?(Recordable) # référentiel : PAS de spine

    type = LegacyRef.for("academy_training_types", 1).new_record
    assert_equal "Stage d'initiation", type.name
    assert_equal "#22C55E", type.color
    assert_equal @hub, type.hub
    assert_not TrainingType.ancestors.include?(Recordable)
  end

  test "référentiels : rejeu × 2 = zéro doublon" do
    importer.run(locations: [ location_row ], types: [ type_row ])
    assert_no_difference [ -> { TrainingLocation.count }, -> { TrainingType.count }, -> { LegacyRef.count } ] do
      report = importer.run(locations: [ location_row ], types: [ type_row ])
      assert_equal 0, report[:locations][:created] + report[:types][:created]
    end
  end

  test "référentiels : fusion par nom dans le hub, sans doublon" do
    existing = @hub.training_locations.create!(name: "Ferme des 4 Sources")
    assert_no_difference -> { TrainingLocation.count } do
      importer.run(locations: [ location_row ])
    end
    assert_equal existing, LegacyRef.for("academy_training_locations", 1).new_record
    assert_equal "Rue du Bois 1, Yvoir", existing.reload.address # champ vide enrichi
  end

  test "le récap agrège aussi locations et types" do
    report = importer.run(locations: [ location_row ], types: [ type_row ], trainings: [ training_row ])
    assert_equal 1, report[:locations][:created]
    assert_equal 1, report[:types][:created]
    assert_equal "academy_training_locations", report[:locations][:table]
    assert_equal "academy_training_types", report[:types][:table]
  end

  # --- 7. Formation ↔ type + lieu (FK nullable, résolues via LegacyRef) ---------

  test "training pose training_type + training_location résolus via LegacyRef" do
    importer.run(
      locations: [ location_row ], types: [ type_row ],
      trainings: [ training_row(training_type_id: 1, training_location_id: 1) ]
    )

    project = project_for(1)
    assert_equal LegacyRef.for("academy_training_types", 1).new_record, project.training_type
    assert_equal LegacyRef.for("academy_training_locations", 1).new_record, project.training_location
    assert_equal @hub, project.training_type.hub
  end

  test "training sans type/lieu → aucun lien, aucun non-résolu spurious" do
    report = importer.run(trainings: [ training_row ])
    assert_nil project_for(1).training_type
    assert_nil project_for(1).training_location
    assert_equal 0, report[:trainings][:unresolved]
  end

  test "type/lieu non encore importés → différés (loggés) puis réparés au rejeu (healing)" do
    # 1er run : le training arrive AVANT ses référentiels → liens différés.
    report = importer.run(trainings: [ training_row(training_type_id: 1, training_location_id: 1) ])
    project = project_for(1)
    assert_not_nil project                       # le projet se crée quand même (FK optionnelle)
    assert_nil project.training_type             # lien différé
    assert_nil project.training_location
    assert_equal 2, report[:trainings][:unresolved]
    assert_equal 1, LegacyUnresolvedRef.where(from_table: "academy_trainings", fk_column: "training_type_id").count
    assert_equal 1, LegacyUnresolvedRef.where(from_table: "academy_trainings", fk_column: "training_location_id").count

    # Les référentiels arrivent, on rejoue → enrich remplit les champs restés vides.
    importer.run(
      locations: [ location_row ], types: [ type_row ],
      trainings: [ training_row(training_type_id: 1, training_location_id: 1) ]
    )
    project.reload
    assert_equal LegacyRef.for("academy_training_types", 1).new_record, project.training_type
    assert_equal LegacyRef.for("academy_training_locations", 1).new_record, project.training_location
  end

  test "rejeu d'un training déjà classé = inchangé (pas d'enrich spurious)" do
    args = { locations: [ location_row ], types: [ type_row ],
             trainings: [ training_row(training_type_id: 1, training_location_id: 1) ] }
    importer.run(**args)
    report = importer.run(**args)
    assert_equal 0, report[:trainings][:enriched]
    assert_equal 1, report[:trainings][:unchanged]
  end

  test "status legacy → booléen present de l'Attendance" do
    importer.run(
      trainings: [ training_row ],
      sessions: [ session_row(id: 1), session_row(id: 2, topic: "Module 2") ],
      registrations: [ registration_row ],
      attendances: [ attendance_row(id: 1, session_id: 1, status: "present"),
                     attendance_row(id: 2, session_id: 2, status: "absent") ]
    )
    assert_equal true,  LegacyRef.for("academy_training_attendances", 1).new_record.present
    assert_equal false, LegacyRef.for("academy_training_attendances", 2).new_record.present
  end

  # --- 8. Retours de séance (session_feedback → SessionFeedback recordable) -----

  test "un retour dont la séance manque → différé (loggé) puis réparé au rejeu" do
    imp = importer
    assert_no_difference -> { SessionFeedback.count } do
      imp.run(trainings: [ training_row ], feedbacks: [ feedback_row ]) # séance absente
    end
    assert_equal 1, LegacyUnresolvedRef.where(from_table: "academy_session_feedbacks").count
    assert_nil LegacyRef.for("academy_session_feedbacks", 1) # aucun LegacyRef → rejouable

    # La séance arrive, on rejoue → le retour se crée et se rattache à la séance.
    importer.run(trainings: [ training_row ], sessions: [ session_row ], feedbacks: [ feedback_row ])
    feedback = LegacyRef.for("academy_session_feedbacks", 1)&.new_record
    assert_not_nil feedback
    assert_equal LegacyRef.for("academy_training_sessions", 1).new_record, feedback.schedule_entry
  end

  test "l'auteur (contact) optionnel est posé au rejeu quand le Contact CRM est résolu" do
    # 1er run : retour créé sans auteur connu (contact CRM pas encore importé).
    importer.run(trainings: [ training_row ], sessions: [ session_row ], feedbacks: [ feedback_row(contact_id: 55) ])
    feedback = LegacyRef.for("academy_session_feedbacks", 1).new_record
    assert_nil feedback.contact # non bloquant : la valeur (note/commentaire) est préservée
    assert_equal 1, LegacyUnresolvedRef.where(from_table: "academy_session_feedbacks", fk_column: "contact_id").count

    # Le Contact CRM arrive (via LegacyRef contacts), on rejoue → l'auteur est réparé (healing).
    crm_contact = @hub.contacts.create!(kind: "person", email: "auteur@example.org", first_name: "Auteur")
    LegacyRef.link!("contacts", 55, crm_contact)
    importer.run(trainings: [ training_row ], sessions: [ session_row ], feedbacks: [ feedback_row(contact_id: 55) ])
    assert_equal crm_contact, feedback.reload.contact
  end

  test "retour sans auteur (contact_id absent) → aucun non-résolu spurious" do
    report = importer.run(trainings: [ training_row ], sessions: [ session_row ], feedbacks: [ feedback_row ])
    assert_nil LegacyRef.for("academy_session_feedbacks", 1).new_record.contact
    assert_equal 0, report[:feedbacks][:unresolved]
  end

  # --- 9. Jours sans formation (holiday → TrainingHoliday, référentiel hub-scopé) -

  test "importe les jours sans formation dans le hub (non recordables)" do
    importer.run(holidays: [ holiday_row ])

    holiday = LegacyRef.for("academy_holidays", 1).new_record
    assert_equal Date.new(2026, 4, 6), holiday.date
    assert_equal @hub, holiday.hub
    assert_equal "", holiday.label # legacy sans libellé → vide (facultatif)
    assert_not TrainingHoliday.ancestors.include?(Recordable) # référentiel : PAS de spine
  end

  test "jours sans formation : rejeu × 2 = zéro doublon" do
    importer.run(holidays: [ holiday_row ])
    assert_no_difference [ -> { TrainingHoliday.count }, -> { LegacyRef.count } ] do
      report = importer.run(holidays: [ holiday_row ])
      assert_equal 0, report[:holidays][:created]
    end
  end

  test "jours sans formation : fusion par date dans le hub, sans doublon" do
    existing = @hub.training_holidays.create!(date: Date.new(2026, 4, 6), label: "Vacances de Pâques")
    assert_no_difference -> { TrainingHoliday.count } do
      importer.run(holidays: [ holiday_row ])
    end
    assert_equal existing, LegacyRef.for("academy_holidays", 1).new_record
    assert_equal "Vacances de Pâques", existing.reload.label # libellé vivant jamais écrasé
  end

  test "le récap agrège aussi les jours sans formation" do
    report = importer.run(holidays: [ holiday_row ], trainings: [ training_row ])
    assert_equal 1, report[:holidays][:created]
    assert_equal "academy_holidays", report[:holidays][:table]
  end

  # --- 9. Packs d'inscription (Phase 6b.2) : pack (+ items) + sélections ---------

  def pack_row(overrides = {}) = { id: 1, training_id: 1, name: "Pack duo", price: 350.0, items: [ { participant_category_id: 1, quantity: 2 } ] }.merge(overrides)
  def registration_pack_row(overrides = {}) = { id: 1, registration_id: 1, pack_id: 1, quantity: 1, unit_price: 350.0 }.merge(overrides)

  test "importe les packs (+ items) et les sélections participant↔pack" do
    importer.run(
      trainings: [ training_row ], categories: [ category_row ], registrations: [ registration_row ],
      packs: [ pack_row ], registration_packs: [ registration_pack_row ]
    )

    # pack → TrainingPack (recordable) sous la ParticipantList de l'activité.
    pack = LegacyRef.for("academy_training_packs", 1).new_record
    assert_equal "Pack duo", pack.name
    assert_equal 35_000, pack.price_cents
    assert_equal project_for(1), pack.activity
    assert_equal "ParticipantList", pack.recording.parent.recordable_type

    # item pack↔tarif (participant_category résolue via LegacyRef).
    category = LegacyRef.for("academy_participant_categories", 1).new_record
    item = pack.training_pack_items.first
    assert_equal category, item.participant_category
    assert_equal 2, item.quantity

    # sélection participant↔pack (prix figé = unit_price legacy).
    participant = LegacyRef.for("academy_training_registrations", 1).new_record
    rp = LegacyRef.for("academy_registration_packs", 1).new_record
    assert_equal participant, rp.participant
    assert_equal pack, rp.training_pack
    assert_equal 35_000, rp.price_cents
  end

  test "packs + sélections : rejeu × 2 = zéro doublon" do
    args = { trainings: [ training_row ], categories: [ category_row ], registrations: [ registration_row ],
             packs: [ pack_row ], registration_packs: [ registration_pack_row ] }
    importer.run(**args)

    assert_no_difference [ -> { TrainingPack.count }, -> { TrainingPackItem.count },
                           -> { RegistrationPack.count }, -> { LegacyRef.count } ] do
      report = importer.run(**args)
      assert_equal 0, report[:packs][:created] + report[:registration_packs][:created]
    end
  end

  test "item de pack dont le tarif manque → différé (loggé) puis réparé au rejeu" do
    importer.run(trainings: [ training_row ], packs: [ pack_row ]) # pas de categories
    pack = LegacyRef.for("academy_training_packs", 1).new_record
    assert_equal 0, pack.training_pack_items.count
    assert LegacyUnresolvedRef.exists?(from_table: "academy_training_packs", fk_column: "participant_category_id")

    importer.run(categories: [ category_row ], packs: [ pack_row ]) # tarif importé → rejeu répare
    assert_equal 1, pack.reload.training_pack_items.count
  end

  test "sélection dont le pack manque → différée (loggée) puis réparée au rejeu" do
    importer.run(trainings: [ training_row ], categories: [ category_row ], registrations: [ registration_row ])
    importer.run(registration_packs: [ registration_pack_row ]) # pack pas encore importé
    assert_nil LegacyRef.for("academy_registration_packs", 1)
    assert LegacyUnresolvedRef.exists?(from_table: "academy_registration_packs")

    importer.run(packs: [ pack_row ], registration_packs: [ registration_pack_row ]) # pack importé → rejeu répare
    rp = LegacyRef.for("academy_registration_packs", 1).new_record
    assert_equal "Pack duo", rp.training_pack.name
    assert_equal project_for(1), rp.participant.recording.bucket
  end

  test "le récap agrège aussi packs et sélections" do
    report = importer.run(
      trainings: [ training_row ], categories: [ category_row ], registrations: [ registration_row ],
      packs: [ pack_row ], registration_packs: [ registration_pack_row ]
    )
    assert_equal 1, report[:packs][:created]
    assert_equal 1, report[:registration_packs][:created]
    assert_equal "academy_training_packs", report[:packs][:table]
    assert_equal "academy_registration_packs", report[:registration_packs][:table]
  end

  # --- 10. Accès My Semisto accordés (access_contact_ids → Project) --------------
  # Mandat Michael 2026-07-10 : remise en place des accès legacy `access_contact_ids`.
  # Les IDs legacy sont RÉSOLUS via LegacyRef("contacts", id) — jamais bruts.

  test "access_contact_ids legacy → 2026 en résolvant CHAQUE id via LegacyRef contacts" do
    michael = @hub.contacts.create!(kind: "person", email: "michael@example.org", first_name: "Michael")
    mohammad = @hub.contacts.create!(kind: "person", email: "mohammad@example.org", first_name: "Mohammad")
    # Les IDs legacy sont choisis HORS de la plage des ids 2026 : en dur, ils
    # finissaient par entrer en collision avec un id auto-incrémenté dès qu'un autre
    # test créait des contacts, et l'assertion « pas de fuite » passait par accident.
    legacy_michael = Contact.maximum(:id).to_i + 10_000
    legacy_mohammad = legacy_michael + 1
    LegacyRef.link!("contacts", legacy_michael, michael)   # id legacy ≠ id 2026 (bases distinctes)
    LegacyRef.link!("contacts", legacy_mohammad, mohammad)

    importer.run(trainings: [ training_row(access_contact_ids: [ legacy_michael, legacy_mohammad ]) ])

    project = project_for(1)
    assert_equal [ michael.id, mohammad.id ].sort, project.access_contact_ids.sort
    refute_includes project.access_contact_ids, legacy_michael, "les IDs legacy bruts ne doivent JAMAIS fuiter"
    refute_includes project.access_contact_ids, legacy_mohammad
  end

  test "access_contact_ids tolère une chaîne JSON (extraction SELECT *)" do
    c = @hub.contacts.create!(kind: "person", email: "eric@example.org", first_name: "Eric")
    LegacyRef.link!("contacts", 125, c)
    importer.run(trainings: [ training_row(access_contact_ids: "[125]") ])
    assert_equal [ c.id ], project_for(1).access_contact_ids
  end

  test "sans access_contact_ids → [] par défaut, aucun non-résolu spurious" do
    report = importer.run(trainings: [ training_row ])
    assert_equal [], project_for(1).access_contact_ids
    assert_equal 0, report[:trainings][:unresolved]
  end

  test "contact d'accès pas encore importé → différé (loggé) puis réparé au rejeu (healing)" do
    # 1er run : le training arrive AVANT le contact d'accès → access laissé vide, loggé.
    report = importer.run(trainings: [ training_row(access_contact_ids: [ 999 ]) ])
    assert_equal [], project_for(1).access_contact_ids
    assert_equal 1, report[:trainings][:unresolved]
    assert_equal 1, LegacyUnresolvedRef.where(from_table: "academy_trainings", target_table: "contacts", target_legacy_id: "999").count

    # Le contact arrive, on rejoue → enrich remplit le champ resté vide.
    late = @hub.contacts.create!(kind: "person", email: "late@example.org", first_name: "Late")
    LegacyRef.link!("contacts", 999, late)
    importer.run(trainings: [ training_row(access_contact_ids: [ 999 ]) ])
    assert_equal [ late.id ], project_for(1).reload.access_contact_ids
  end

  test "rejeu d'un training avec accès déjà posé = inchangé (pas d'enrich spurious)" do
    c = @hub.contacts.create!(kind: "person", email: "orga@example.org", first_name: "Orga")
    LegacyRef.link!("contacts", 42, c)
    args = { trainings: [ training_row(access_contact_ids: [ 42 ]) ] }
    importer.run(**args)
    report = importer.run(**args)
    assert_equal 0, report[:trainings][:enriched]
    assert_equal 1, report[:trainings][:unchanged]
  end

  # --- 11. Albums photos (photo_album_url, 2 niveaux) ------------------------
  # Retour Michael 2026-07-11 : les liens Google Photos du legacy doivent suivre —
  # `academy_trainings.photo_album_url` → Project et
  # `academy_training_sessions.photo_album_url` → ScheduleEntry. Règle stricte
  # fill-if-empty : jamais d'écrasement d'un album saisi côté 2026.

  ALBUM_TRAINING = "https://photos.app.goo.gl/formation".freeze
  ALBUM_SESSION  = "https://photos.app.goo.gl/seance".freeze

  test "photo_album_url legacy → Project (formation) et ScheduleEntry (séance)" do
    importer.run(
      trainings: [ training_row(photo_album_url: ALBUM_TRAINING) ],
      sessions: [ session_row(photo_album_url: ALBUM_SESSION) ]
    )

    assert_equal ALBUM_TRAINING, project_for(1).photo_album_url
    assert_equal ALBUM_SESSION, LegacyRef.for("academy_training_sessions", 1).new_record.photo_album_url
  end

  test "albums : fill-if-empty — une valeur 2026 non vide n'est JAMAIS écrasée" do
    # 1er run sans albums legacy, puis les formateurs saisissent côté 2026.
    importer.run(trainings: [ training_row ], sessions: [ session_row ])
    project_for(1).update!(photo_album_url: "https://photos.app.goo.gl/saisi-2026")
    entry = LegacyRef.for("academy_training_sessions", 1).new_record
    entry.update!(photo_album_url: "https://photos.app.goo.gl/seance-2026")

    # Rejeu avec des albums legacy différents → la prod vivante fait foi.
    importer.run(
      trainings: [ training_row(photo_album_url: ALBUM_TRAINING) ],
      sessions: [ session_row(photo_album_url: ALBUM_SESSION) ]
    )

    assert_equal "https://photos.app.goo.gl/saisi-2026", project_for(1).reload.photo_album_url
    assert_equal "https://photos.app.goo.gl/seance-2026", entry.reload.photo_album_url
  end

  test "albums : le rejeu remplit un champ resté vide (healing) puis reste idempotent" do
    # 1er run : le legacy n'a pas encore d'album (ou colonne ignorée).
    importer.run(trainings: [ training_row ], sessions: [ session_row ])
    assert_equal "", project_for(1).photo_album_url

    # L'album apparaît côté legacy → le rejeu enrichit le champ vide.
    args = {
      trainings: [ training_row(photo_album_url: ALBUM_TRAINING) ],
      sessions: [ session_row(photo_album_url: ALBUM_SESSION) ]
    }
    importer.run(**args)
    assert_equal ALBUM_TRAINING, project_for(1).reload.photo_album_url
    assert_equal ALBUM_SESSION, LegacyRef.for("academy_training_sessions", 1).new_record.photo_album_url

    # Run ×2 identique : zéro doublon, tout inchangé.
    report = importer.run(**args)
    assert_equal 1, Project.where(kind: "academy", hub: @hub, name: "Design de jardin-forêt").count
    assert_equal 1, ScheduleEntry.where(photo_album_url: ALBUM_SESSION).count
    assert_equal 1, report[:trainings][:unchanged]
    assert_equal 1, report[:sessions][:unchanged]
  end
end
