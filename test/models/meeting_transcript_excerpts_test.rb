require "test_helper"

# #1109 (ISC-1016) — LA RÈGLE DE CHOIX DES RÉPLIQUES, gelée.
#
# La modale montrait UN extrait, pris sur la première réplique parlante de la
# voix, tronqué à 90 caractères. C'est le pire endroit possible : les premières
# secondes d'une réunion sont des salutations et des réglages de micro,
# interchangeables entre les personnes.
#
# La règle qui remplace ça est écrite dans le modèle et gelée ici : on découpe
# les répliques de la voix en tranches égales de sa participation et on garde
# de chaque tranche LA PLUS LONGUE. « Les cinq premières » serait exactement le
# défaut d'aujourd'hui, en plus long — c'est la contre-épreuve de chaque test
# ci-dessous.
class MeetingTranscriptExcerptsTest < ActiveSupport::TestCase
  setup do
    @organizer = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 17)),
      title: "Visio")
    @entry = @recording.recordable
  end

  # Une réunion d'une heure et demie à deux voix : la voix A ouvre par des
  # bribes (« Allô ? », « Tu m'entends ? ») et ne dit quelque chose d'elle-même
  # qu'au milieu et vers la fin — exactement la forme mesurée sur la réunion
  # « Visio avec Coralie Haddadi » (1 h 36, 215 répliques).
  def hollow_opening_transcript
    rows = []
    second = 0.0
    30.times do |i|
      rows << ligne("speaker_0", "Oui.", second)
      second += 12
      rows << ligne("speaker_1", "Bribe #{i}.", second)
      second += 12
    end
    # Le milieu et la fin : c'est LÀ que la voix A se nomme.
    rows << ligne("speaker_0", "Chez nous, on a Camille aussi, et c'est elle qui suit la pépinière depuis mars.", second)
    second += 40
    30.times do |i|
      rows << ligne("speaker_1", "Bribe tardive #{i}.", second)
      second += 12
      rows << ligne("speaker_0", "Ok.", second)
      second += 12
    end
    rows << ligne("speaker_0", "Je récapitule : je m'occupe du devis d'irrigation et Camille reprend le calendrier de greffe.", second)
    rows
  end

  def ligne(speaker, text, start)
    { "speaker" => speaker, "text" => text, "start" => start, "end" => start + 8.0 }
  end

  def deposer(rows)
    MeetingTranscript.drop_json!(entry: @entry, by: @organizer, contenu: rows)
  end

  test "les extraits retenus sont les répliques LONGUES, pas les cinq premières" do
    transcript = deposer(hollow_opening_transcript)
    excerpts = transcript.excerpts_for("speaker_0")

    assert_equal 5, excerpts.size
    texts = excerpts.map { |e| e["text"] }
    assert_includes texts, "Chez nous, on a Camille aussi, et c'est elle qui suit la pépinière depuis mars."
    assert_includes texts, "Je récapitule : je m'occupe du devis d'irrigation et Camille reprend le calendrier de greffe."

    # LA CONTRE-ÉPREUVE de la règle : « les cinq premières » ne retiendrait que
    # des « Oui. » — cinq fois le même rien.
    five_first = transcript.lines.select { |l| l["speaker"] == "speaker_0" }.first(5).map { |l| l["text"] }
    assert_equal [ "Oui." ] * 5, five_first
    refute_equal five_first, texts, "la règle retomberait sur le défaut d'avant"
  end

  test "les extraits COUVRENT la réunion, ils ne se serrent pas au début" do
    transcript = deposer(hollow_opening_transcript)
    excerpts = transcript.excerpts_for("speaker_0")

    duration = transcript.lines.last["end"] - transcript.lines.first["start"]
    cover = excerpts.last["start"] - excerpts.first["start"]
    assert_operator cover, :>=, duration * 2 / 3.0,
                    "les extraits couvrent moins des deux tiers de la réunion"

    # Et ils sont dans l'ordre du transcript : un écran qui saute d'un bout à
    # l'autre ne se lit pas.
    ranks = excerpts.map { |e| e["rang"] }
    assert_equal ranks.sort, ranks
  end

  test "une réplique de trois mots ne chasse pas une réplique parlante de sa tranche" do
    rows = [
      ligne("speaker_0", "Bonjour.", 0),
      ligne("speaker_0", "On peut commencer par le devis d'irrigation des trois planches du nord ?", 10),
      ligne("speaker_0", "Oui.", 30),
      ligne("speaker_0", "Le goutte-à-goutte revient à 2 400 € posé, pose et raccord compris.", 40)
    ]
    transcript = deposer(rows)
    excerpts = transcript.excerpts_for("speaker_0", limite: 2)

    assert_equal 2, excerpts.size
    assert_equal [ "On peut commencer par le devis d'irrigation des trois planches du nord ?",
                   "Le goutte-à-goutte revient à 2 400 € posé, pose et raccord compris." ],
                 excerpts.map { |e| e["text"] }
  end

  test "les extraits ne sont PAS tronqués — on lit la phrase entière" do
    long = "Je reprends depuis le début parce que ce n'est pas clair : " \
             "la pépinière-école produit les porte-greffes, Camille greffe en février, " \
             "et c'est seulement en avril qu'on sait combien de plants partent en jardin-forêt."
    assert_operator long.length, :>, MeetingTranscript::EXCERPT_LENGTH

    transcript = deposer([ ligne("speaker_0", "Oui.", 0), ligne("speaker_0", long, 10) ])
    excerpts = transcript.excerpts_for("speaker_0", limite: 1)

    assert_equal [ long ], excerpts.map { |e| e["text"] }
    refute_includes excerpts.first["text"], "…"
  end

  test "moins de répliques que d'extraits demandés : on rend ce qu'il y a, sans doublon" do
    transcript = deposer([ ligne("speaker_0", "Une seule phrase, et c'est tout.", 0),
                           ligne("speaker_1", "Moi aussi.", 10) ])
    excerpts = transcript.excerpts_for("speaker_0")

    assert_equal 1, excerpts.size
    assert_equal excerpts.map { |e| e["rang"] }.uniq, excerpts.map { |e| e["rang"] }
  end

  test "une voix inconnue ne rend rien plutôt que de lever" do
    transcript = deposer([ ligne("speaker_0", "Bonjour à toutes et à tous.", 0) ])
    assert_equal [], transcript.excerpts_for("speaker_42")
  end

  test "chaque extrait porte ses bornes, quand la ligne en a — et rien quand elle n'en a pas" do
    transcript = deposer(hollow_opening_transcript)
    excerpt = transcript.excerpts_for("speaker_0").first
    assert excerpt["start"].present?
    assert excerpt["end"].present?

    without_time = MeetingTranscript.drop_json!(entry: @entry, by: @organizer,
      contenu: [ { "speaker" => "speaker_0", "text" => "Un transcript déposé à la main n'a pas d'horodatage." } ])
    assert_nil without_time.excerpts_for("speaker_0").first["start"]
  end

  test "la voix expose ses extraits — c'est le transcript qui sait les choisir" do
    transcript = deposer(hollow_opening_transcript)
    voice = transcript.speakers.find_by(label: "speaker_0")

    assert_equal transcript.excerpts_for("speaker_0"), voice.excerpts
    # La colonne d'UN extrait survit : la pastille et l'API s'en servent encore.
    assert voice.excerpt.present?
  end
end
