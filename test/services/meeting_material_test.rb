require "test_helper"

# T8 Réunions (ISC-815, #1057) — LA MATIÈRE d'un compte rendu : ce que le job
# donne à lire à Nova. Le point du banc : le CR se rédige sans transcription
# quand il n'y en a pas, et l'embarque dès qu'il y en a une de prête — avec, en
# bout de chaîne, la conséquence qui manquait : le prompt cesse alors d'annoncer
# à Nova une transcription absente.
class MeetingMaterialTest < ActiveSupport::TestCase
  setup do
    @orga = users(:one)
    @membre = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga)
    [ @orga, @membre ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 17)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id, @membre.id ])
    @entry.update!(meeting_type: @hub.meeting_types.create!(name: "Semisto Day"))
  end

  def derouler!
    @entry.start_meeting!(@orga)
    @entry.end_meeting!(@orga)
  end

  test "la matière rassemble ordre du jour, notes, actions et fil — sans transcript" do
    @entry.agenda_items.create!(kind: "point", title: "Parcelle sud", owner: @membre, duration_minutes: 45, position: 0)
    @entry.agenda_items.create!(kind: "pause", duration_minutes: 15, position: 1)
    Current.user = @membre
    @entry.meeting_notes.create!(user: @membre, body: "<p>Irrigation : second devis à demander.</p>")
    Current.user = nil
    @entry.meeting_actions.create!(body: "Demander un second devis", created_by: @membre, owner: @orga)
    @recording.comment!(creator: @membre, body: "<p>Je voudrais qu'on parle du bar.</p>")
    derouler!

    material = MeetingMaterial.new(@entry)
    text = material.to_s

    refute material.transcript?, "aucun transcript déposé : la matière n'en invente pas"
    assert_includes text, "Semisto Day — automne"
    assert_includes text, "Type de réunion : Semisto Day"
    assert_includes text, "Point : Parcelle sud"
    assert_includes text, "45 min"
    assert_includes text, "Pause"
    assert_includes text, "Notes de #{@membre.display_name}"
    assert_includes text, "Irrigation : second devis à demander."
    assert_includes text, "Demander un second devis"
    assert_includes text, "ouverte"
    assert_includes text, "Je voudrais qu'on parle du bar."
    refute_includes text, "# Transcription"
  end

  test "chaque commentaire est situé avant / pendant / après d'après les horodatages" do
    before = @recording.comment!(creator: @membre, body: "<p>Sujet à ajouter.</p>")
    before.update_columns(created_at: 3.days.ago)
    derouler!
    # Démarrage et fin tombent à la même seconde dans un test : on écarte les
    # bornes, sinon « pendant » est une fenêtre vide et le banc ne prouve rien.
    @entry.update_columns(meeting_ended_at: @entry.meeting_started_at + 2.hours)
    during = @recording.comment!(creator: @membre, body: "<p>Le devis est dans Docs.</p>")
    during.update_columns(created_at: @entry.meeting_started_at + 1.minute)
    after = @recording.comment!(creator: @membre, body: "<p>Merci pour la journée.</p>")
    after.update_columns(created_at: @entry.meeting_ended_at + 3.hours)

    text = MeetingMaterial.new(@entry.reload).to_s
    assert_includes text, "[avant] #{@membre.display_name} : Sujet à ajouter."
    assert_includes text, "[pendant] #{@membre.display_name} : Le devis est dans Docs."
    assert_includes text, "[après] #{@membre.display_name} : Merci pour la journée."
  end

  test "les présents réels et les absents sont nommés séparément" do
    @entry.start_meeting!(@orga)
    @entry.touch_presence!(@orga)
    @entry.end_meeting!(@orga)

    text = MeetingMaterial.new(@entry.reload).to_s
    assert_includes text, "Présents : #{@orga.display_name}"
    assert_includes text, "Invités absents : #{@membre.display_name}"
  end

  # Un VRAI transcript, déposé par la porte JSON — celle qu'a empruntée la
  # première réunion transcrite. Le banc simulait la méthode par un
  # `define_singleton_method` tant que le pont n'existait pas : il prouvait la
  # place vide, et il a passé au vert pendant tout le temps où la place est
  # restée vide en production.
  def deposer_transcript!(statut: nil)
    transcript = MeetingTranscript.deposer_json!(entry: @entry, by: @orga, contenu: [
      { "speaker" => "SPEAKER_00", "text" => "On attaque la parcelle sud." },
      { "speaker" => "SPEAKER_01", "text" => "Le goutte-à-goutte revient à 2 400 € posé." }
    ])
    transcript.speakers.find_by(label: "SPEAKER_00").attribuer!(@orga.id)
    transcript.update!(status: statut) if statut
    @entry.reload
    transcript
  end

  test "un transcript prêt entre dans la matière, voix nommées, sans rien changer d'autre" do
    derouler!
    deposer_transcript!

    material = MeetingMaterial.new(@entry)
    assert material.transcript?
    assert_includes material.to_s, "# Transcription"
    assert_includes material.to_s, "#{@orga.display_name} : On attaque la parcelle sud."
    assert_includes material.to_s, "SPEAKER_01 : Le goutte-à-goutte revient à 2 400 € posé."
  end

  test "un transcript encore en travail n'entre pas dans la matière" do
    derouler!
    deposer_transcript!(statut: "processing")

    material = MeetingMaterial.new(@entry)
    refute material.transcript?
    refute_includes material.to_s, "# Transcription"
  end

  # LA CONSÉQUENCE — le défaut de #1057 tel que Michael l'a lu : le compte rendu
  # annonçait « aucune transcription disponible » au-dessus d'un transcript prêt.
  # Aucune ligne de `meeting_minutes.rb` ne change ; c'est le pont qui manquait.
  test "avec un transcript prêt, la demande faite à Nova cesse de dire qu'il n'y en a pas" do
    derouler!
    without = MeetingMinutes.prompt(MeetingMaterial.new(@entry), nil)
    assert_includes without, "Aucune transcription", "sans transcript, la demande le dit franchement"

    deposer_transcript!
    with = MeetingMinutes.prompt(MeetingMaterial.new(@entry), nil)
    refute_includes with, "Aucune transcription"
    assert_includes with, "On attaque la parcelle sud."
  end

  # ISC-1063 (#1168) — Nova ne doit ni raconter un point que personne n'a abordé,
  # ni passer sous silence un point réglé au café. Trois destins, trois mentions
  # distinctes dans la matière.
  test "l'ordre du jour distingue traité EN séance, traité HORS séance et non traité" do
    Current.user = @orga
    in_class_session = @entry.agenda_items.create!(kind: "point", title: "Parcelle sud", position: 0)
    outside_class_session = @entry.agenda_items.create!(kind: "point", title: "Devis irrigation", position: 1)
    @entry.agenda_items.create!(kind: "point", title: "Divers", position: 2)
    Current.user = nil

    # Réglé au café : marqué traité sans que le curseur y passe jamais.
    outside_class_session.cover!(@orga)

    @entry.start_meeting!(@orga)
    @entry.move_to_agenda_item!(in_class_session, @orga)
    in_class_session.cover!(@orga)
    @entry.end_meeting!(@orga)

    text = MeetingMaterial.new(@entry).to_s

    assert_includes text, "Point : Parcelle sud (traité en séance)"
    assert_includes text, "Point : Devis irrigation (traité hors séance)"
    assert_includes text, "Point : Divers (non traité)"
  end

  # ── ISC-1068 (#1169) — LE COMPTE RENDU PART DES NOTES DE POINT ──────────────
  #
  # Michael, 2026-09-09 : « même si on n'enregistre pas la réunion avec un micro
  # et qu'on ne fait pas de retranscription, on peut partir de ces notes, de
  # l'ordre du jour, de chaque point, et en faire un compte rendu propre ».

  test "les notes de POINT sont structurées par ordre du jour et passent AVANT les notes personnelles" do
    Current.user = @orga
    sud = @entry.agenda_items.create!(kind: "point", title: "Parcelle sud", owner: @membre, position: 0)
    quote = @entry.agenda_items.create!(kind: "point", title: "Devis irrigation", position: 1)
    @entry.agenda_items.create!(kind: "point", title: "Divers", position: 2)
    Current.user = nil

    AgendaNote.write!(agenda_item: sud, user: @membre, html: "<div>Trois cents plants commandés.</div>")
    AgendaNote.write!(agenda_item: quote, user: @orga, html: "<div>Second devis attendu pour vendredi.</div>")
    Current.user = @membre
    @entry.meeting_notes.create!(user: @membre, body: "<p>Ma note perso.</p>")
    Current.user = nil
    derouler!

    material = MeetingMaterial.new(@entry)
    text = material.to_s

    assert material.point_notes?
    assert_includes text, "# Notes prises par point d'ordre du jour"
    assert_includes text, "## Parcelle sud (#{@membre.display_name} · non traité)"
    assert_includes text, "Trois cents plants commandés."
    assert_includes text, "## Devis irrigation (non traité)"
    assert_includes text, "Second devis attendu pour vendredi."
    refute_includes text, "## Divers", "un point non documenté n'a pas de bloc de notes"

    assert text.index("# Notes prises par point") < text.index("# Prises de notes"),
           "les notes de point passent AVANT les notes de séance personnelles"
    assert text.index("# Ordre du jour") < text.index("# Notes prises par point"),
           "la matière suit l'ordre du jour"
  end

  test "l'ordre des blocs suit l'ordre des POINTS, pas l'ordre d'écriture" do
    Current.user = @orga
    first = @entry.agenda_items.create!(kind: "point", title: "Parcelle sud", position: 0)
    second = @entry.agenda_items.create!(kind: "point", title: "Devis irrigation", position: 1)
    Current.user = nil

    AgendaNote.write!(agenda_item: second, user: @orga, html: "<div>écrit en premier</div>")
    AgendaNote.write!(agenda_item: first, user: @orga, html: "<div>écrit en second</div>")

    text = MeetingMaterial.new(@entry).to_s
    assert text.index("## Parcelle sud") < text.index("## Devis irrigation")
  end

  test "SANS transcription mais AVEC des notes de point, la matière n'est pas muette" do
    Current.user = @orga
    sud = @entry.agenda_items.create!(kind: "point", title: "Parcelle sud", position: 0)
    Current.user = nil
    AgendaNote.write!(agenda_item: sud, user: @membre, html: "<div>Trois cents plants commandés.</div>")
    derouler!

    material = MeetingMaterial.new(@entry)
    refute material.transcript?
    assert material.point_notes?
    assert_includes material.to_s, "Trois cents plants commandés."

    # Et la demande faite à Nova le lui DIT, plutôt que d'espérer qu'elle le voie.
    request = MeetingMinutes.prompt(material, nil)
    assert_includes request, "Aucune transcription"
    assert_includes request, "POINT PAR POINT"
    assert_includes request, "Suis l'ordre du jour"
  end

  test "sans notes de point, la consigne « suis l'ordre du jour » ne s'invite pas" do
    Current.user = @orga
    @entry.agenda_items.create!(kind: "point", title: "Parcelle sud", position: 0)
    Current.user = nil
    derouler!

    material = MeetingMaterial.new(@entry)
    refute material.point_notes?
    refute_includes material.to_s, "# Notes prises par point"
    refute_includes MeetingMinutes.prompt(material, nil), "POINT PAR POINT"
  end

  test "une note OUVERTE mais vide ne fabrique pas un bloc de matière" do
    Current.user = @orga
    sud = @entry.agenda_items.create!(kind: "point", title: "Parcelle sud", position: 0)
    Current.user = nil
    AgendaNote.write!(agenda_item: sud, user: @orga, html: "<div></div>")

    material = MeetingMaterial.new(@entry)
    refute material.point_notes?
    refute_includes material.to_s, "# Notes prises par point"
  end

  test "les décisions consignées en séance entrent telles quelles dans la matière" do
    @entry.meeting_decisions.create!(subject: "Serre", outcome: "On la garde comme abri de rempotage.", created_by: @orga)
    derouler!

    material = MeetingMaterial.new(@entry)
    assert_includes material.to_s, "# Décisions consignées en séance"
    assert_includes material.to_s, "- Serre : On la garde comme abri de rempotage."
    assert_equal 1, material.sources["decisions"]
  end
end
