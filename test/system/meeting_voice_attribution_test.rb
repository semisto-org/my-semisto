require "application_system_test_case"

# #1109 (ISC-1015→1019) — L'ÉCRAN « Attribuer les voix », au navigateur.
#
# Michael, le 2026-09-04 : « On ne sait pas attribuer les voix avec uniquement
# 3 phrases affichées. […] MacWhisper me permet de lire l'audio d'une phrase,
# afin de reconnaître la personne qui parle. » Ce banc prouve les quatre choses
# que la modale ne permettait pas : plusieurs répliques par voix, le transcript
# sous les yeux, le renommage à vue, et l'enregistrement au fil de l'écoute.
#
# CE QUI N'EST PAS PROUVÉ ICI, et qui ne peut pas l'être : qu'un son sorte des
# haut-parleurs. Un banc headless n'a pas d'oreilles. Ce qui EST prouvé, c'est
# que le bouton porte la bonne cible et que le contrôleur la pose sur l'élément
# <audio> — la tête de lecture vise le bon passage.
class MeetingVoiceAttributionTest < ApplicationSystemTestCase
  setup do
    @orga = users(:one)
    @hub = hubs(:wallonie)
    @lecteur = users(:two)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @orga, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 2.days.ago.change(hour: 9),
                                                                  ends_at: 2.days.ago.change(hour: 17)),
                                    title: "Visio avec Coralie")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id, @lecteur.id ])
    @entry.update!(meeting_started_at: 2.days.ago.change(hour: 9, min: 30),
                   meeting_ended_at: 2.days.ago.change(hour: 11, min: 6))
  end

  # Une réunion à deux voix dont les premières répliques ne disent rien — la
  # forme mesurée sur « Visio avec Coralie Haddadi » (1 h 36, 215 répliques).
  def repliques
    lignes = []
    seconde = 0.0
    6.times do |i|
      lignes << { "speaker" => "speaker_0", "text" => "Oui.", "start" => seconde, "end" => seconde + 2 }
      seconde += 10
      lignes << { "speaker" => "speaker_1", "text" => "Bribe #{i}.", "start" => seconde, "end" => seconde + 2 }
      seconde += 10
    end
    lignes << { "speaker" => "speaker_0",
                "text" => "Chez nous, on a Camille aussi, et c'est elle qui suit la pépinière depuis mars.",
                "start" => 120.0, "end" => 128.0 }
    lignes << { "speaker" => "speaker_1",
                "text" => "Le goutte-à-goutte des trois planches revient à 2 400 € posé, raccords compris.",
                "start" => 130.0, "end" => 140.0 }
    lignes
  end

  def deposer!(avec_audio: false)
    if avec_audio
      transcript = MeetingTranscript.deposer_audio!(entry: @entry, by: @orga, fichier: fichier_wav)
      transcript.mark_ready!(lines: repliques, duration_seconds: 200)
      transcript
    else
      transcript = MeetingTranscript.deposer_json!(entry: @entry, by: @orga, contenu: repliques)
      # `source: "server"` : c'est la diarisation qui produit les étiquettes
      # `speaker_0`, et c'est elle qui les fait lire « Voix A ». Un transcript
      # marqué « déposé » garde l'étiquette telle quelle (MacWhisper y écrit
      # souvent un prénom) — ce n'est pas le cas qu'on regarde ici.
      transcript.update!(source: "server")
      transcript
    end
  end

  # Un vrai WAV, silencieux, de trois minutes : Chrome doit pouvoir en lire les
  # métadonnées pour qu'un `currentTime` à 120 s soit accepté. Un fichier trop
  # court ferait passer le banc pour de mauvaises raisons.
  def fichier_wav
    chemin = Rails.root.join("tmp", "attribution-#{SecureRandom.hex(4)}.wav")
    taux = 8000
    octets = taux * 2 * 180
    entete = [ "RIFF", 36 + octets, "WAVE", "fmt ", 16, 1, 1, taux, taux * 2, 2, 16, "data", octets ]
    File.binwrite(chemin, entete.pack("a4Va4a4VvvVVvva4V") + ("\0" * octets))
    Rack::Test::UploadedFile.new(chemin, "audio/wav")
  end

  # 390 px — la largeur que Michael regarde sur son téléphone. Le helper maison
  # capturait à 414 ; depuis #1215 il capture à 390 par émulation d'appareil.
  def capture_390(nom)
    dossier = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dossier)
    page.driver.browser.manage.window.resize_to(390, 900)
    hauteur = page.evaluate_script("Math.max(document.body.scrollHeight, document.documentElement.scrollHeight)").to_i
    page.driver.browser.manage.window.resize_to(390, [ hauteur + 80, 900 ].max)
    page.execute_script("window.scrollTo(0, 0)")
    page.save_screenshot(dossier.join("#{nom}-mobile390.png").to_s)
    page.driver.browser.manage.window.resize_to(*DESKTOP)
  end

  test "la pastille mène à l'ÉCRAN, où le transcript entier accompagne les sélecteurs" do
    deposer!
    sign_in_as @lecteur
    visit schedule_entry_path(@recording)

    assert_selector "[data-testid=transcript-voices]", text: "Voix attribuées · 0/2", wait: ATTENTE_SERVEUR
    js_click "[data-testid=transcript-voices]"

    # ISC-1015 — une PAGE, plus une modale : l'adresse change.
    assert_selector "[data-testid=transcript-voices-page]", wait: ATTENTE_SERVEUR
    assert_no_selector "dialog[data-testid=transcript-voices-modal]"
    assert_equal voices_schedule_entry_transcript_path(@recording), URI.parse(page.current_url).path

    # ISC-1016 — plusieurs répliques par voix, et la parlante y est.
    assert_selector "[data-testid=transcript-voice-row]", count: 2
    assert_selector "[data-testid=transcript-voice-row][data-voice-label=speaker_0] [data-testid=transcript-voice-excerpt]",
                    minimum: 2
    assert_selector "[data-testid=transcript-voice-excerpt]", text: /on a Camille aussi/

    # ISC-1015 — le transcript ENTIER est là, pendant qu'on attribue.
    assert_selector "[data-testid=transcript-line]", count: repliques.size
    assert_selector "[data-testid=transcript-voices-counter]", text: "0 voix sur 2 attribuée"
  end

  test "attribuer une voix renomme ses répliques SANS rechargement, et le compteur suit" do
    transcript = deposer!
    sign_in_as @lecteur
    visit voices_schedule_entry_transcript_path(@recording)
    wait_for_stimulus("voice-attribution")

    voix_a = transcript.speakers.find_by(label: "speaker_0")
    lignes_a = repliques.count { |l| l["speaker"] == "speaker_0" }
    assert_selector "[data-testid=transcript-speaker][data-voice-label=speaker_0]", text: "Voix A", count: lignes_a

    # LE TÉMOIN DE NON-RECHARGEMENT : un objet posé dans la page. S'il survit,
    # c'est que le document n'a pas été remplacé — mesuré au DOM, pas au flash.
    page.execute_script("window.__tnTemoin = 'vivant'")

    js_fill "voices[#{voix_a.id}]", "user:#{@orga.id}"

    # ISC-1018 — TOUTES les répliques de la voix B changent de nom, tout de suite.
    assert_selector "[data-testid=transcript-speaker][data-voice-label=speaker_0]",
                    text: @orga.display_name, count: lignes_a, wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=transcript-voices-counter]", text: "1 voix sur 2 attribuée"
    # L'autre voix n'a pas bougé : le renommage vise SA voix, pas toutes.
    assert_selector "[data-testid=transcript-speaker][data-voice-label=speaker_1]", text: "Voix B"
    assert_equal "vivant", page.evaluate_script("window.__tnTemoin"),
                 "la page a été rechargée — le renommage doit être vif"

    # ISC-1019 — c'est PARTI, sans bouton final : la base le dit.
    assert_eventually(@orga.id) { voix_a.reload.user_id }
    assert_selector "[data-testid=transcript-voice-state][data-voice-label=speaker_0]", text: "enregistré"

    # Et le travail ne se perd pas : on revient, la voix est toujours attribuée.
    visit voices_schedule_entry_transcript_path(@recording)
    assert_selector "[data-testid=transcript-voices-counter]", text: "1 voix sur 2 attribuée", wait: ATTENTE_SERVEUR
    assert_equal "user:#{@orga.id}",
                 find("[data-testid=transcript-voice-row][data-voice-label=speaker_0] select").value
    screenshot_fullpage("1109-attribution-voix")
    capture_390("1109-attribution-voix")
  end

  test "un transcript sans enregistrement n'affiche AUCUN bouton de lecture" do
    deposer!
    sign_in_as @lecteur
    visit voices_schedule_entry_transcript_path(@recording)

    assert_selector "[data-testid=transcript-no-audio]", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=transcript-audio-element]"
    assert_no_selector "[data-testid=transcript-line-play]"
    assert_no_selector "[data-testid=transcript-excerpt-play]"
  end

  # ISC-1017 — CE QUI EST VÉRIFIABLE d'une écoute dans un banc sans oreilles :
  # le bouton porte la borne de SA réplique, et le contrôleur la pose sur
  # l'élément <audio>. Le son lui-même n'est pas vérifié, et la PR le dit.
  test "chaque réplique porte son bouton, et l'écouter positionne la tête de lecture" do
    deposer!(avec_audio: true)
    sign_in_as @lecteur
    visit voices_schedule_entry_transcript_path(@recording)
    wait_for_stimulus("voice-attribution")

    assert_selector "[data-testid=transcript-audio-element]"
    assert_selector "[data-testid=transcript-line-play]", count: repliques.size

    # La réplique parlante de la voix A commence à 120 s.
    bouton = "[data-testid=transcript-line][data-voice-label=speaker_0] [data-voice-attribution-start-param='120.0']"
    assert_selector bouton, text: "2:00"
    js_click bouton

    # Le contrôleur a posé la cible, puis l'a portée sur l'élément.
    assert_equal "120", page.evaluate_script("document.querySelector('[data-testid=transcript-audio-element]').dataset.cible")
    assert_eventually(true, timeout: ATTENTE_SERVEUR) do
      position = page.evaluate_script("document.querySelector('[data-testid=transcript-audio-element]').currentTime").to_f
      (position - 120.0).abs < 2.0
    end

    # Se REPOSITIONNER : une autre réplique, une autre cible.
    autre = "[data-testid=transcript-line][data-voice-label=speaker_1] [data-voice-attribution-start-param='130.0']"
    js_click autre
    assert_equal "130", page.evaluate_script("document.querySelector('[data-testid=transcript-audio-element]').dataset.cible")
    assert_eventually(true, timeout: ATTENTE_SERVEUR) do
      position = page.evaluate_script("document.querySelector('[data-testid=transcript-audio-element]').currentTime").to_f
      (position - 130.0).abs < 2.0
    end
    screenshot_fullpage("1109-attribution-ecoute")
  end
end
