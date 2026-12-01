require "application_system_test_case"

# Phase 12 T7 — LE TRANSCRIPT au navigateur, de bout en bout.
#
# Le parcours qui compte, celui de D8 : le chemin de secours ne dépend d'AUCUN
# binaire, et c'est justement lui qu'on peut prouver ici. Un simple membre colle
# un JSON `{speaker, text}` (la forme exacte d'un export MacWhisper) → les voix
# détectées apparaissent → il en attribue deux sur l'ÉCRAN d'attribution
# (#1109) → le transcript s'ouvre avec les NOMS. La LECTURE reste une modale
# (D14) ; l'attribution, elle, a sa page depuis #1109.
#
# Le second banc prouve le badge « reconnue » (ISC-825/D16) : une empreinte
# enrôlée pré-attribue la voix, et l'humain garde le dernier mot.
#
# Sert aussi de banc de captures pour la PR.
class MeetingTranscriptTest < ApplicationSystemTestCase
  setup do
    @orga = users(:one)
    @hub = hubs(:wallonie)
    @orga.memberships.find_by(hub: @hub).update!(created_at: 10.years.ago)
    @lecteur = users(:two) # membre simple : c'est LUI qui prouve l'ouverture (D8)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @orga, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 2.days.ago.change(hour: 9),
                                                                  ends_at: 2.days.ago.change(hour: 17)),
                                    title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id, @lecteur.id ])
    @entry.update!(meeting_started_at: 2.days.ago.change(hour: 9, min: 30),
                   meeting_ended_at: 2.days.ago.change(hour: 16, min: 5))
  end

  # La forme vérifiée sur un vrai export MacWhisper de Michael.
  TRANSCRIPT = [
    { speaker: "speaker_0", text: "On attaque la parcelle sud — tu nous refais le point sur le devis d'irrigation ?" },
    { speaker: "speaker_1", text: "Le goutte-à-goutte des trois planches revient à 2 400 € posé." },
    { speaker: "speaker_0", text: "D'accord, on le met dans les actions." }
  ].freeze

  test "un membre colle un transcript, attribue deux voix, et le lit avec les noms" do
    sign_in_as @lecteur
    visit schedule_entry_path(@recording)

    # La section est là, vide, ses deux dépôts ouverts (D8).
    assert_selector "[data-testid=meeting-transcript-section]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=meeting-transcript-empty]", text: "Rien de déposé"
    assert_selector "[data-testid=transcript-audio-form]"

    # LE chemin de secours : coller le JSON, sans aucun binaire côté serveur.
    js_fill "transcript_json", TRANSCRIPT.to_json
    js_submit "[data-testid=transcript-json-submit]"

    # Les pastilles du mockup Après : le transcript, et les voix à attribuer.
    assert_selector "[data-testid=transcript-status]", text: "transcript déposé", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=transcript-voices]", text: "Voix attribuées · 0/2"
    screenshot_fullpage("reunions-t7-apres")

    # #1109 (ISC-1015) — l'attribution a son ÉCRAN, plus une modale.
    js_click "[data-testid=transcript-voices]"
    assert_selector "[data-testid=transcript-voices-page]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=transcript-voice-row]", count: 2
    assert_selector "[data-testid=transcript-voice-excerpt]", text: /On attaque la parcelle sud/
    screenshot_fullpage("reunions-t7-ecran-voix")

    # #1109 (ISC-1019) — chaque sélecteur part SEUL, sans bouton final.
    voix = @entry.reload.meeting_transcript.speakers.to_a
    js_fill "voices[#{voix.first.id}]", "user:#{@orga.id}"
    js_fill "voices[#{voix.second.id}]", "user:#{@lecteur.id}"
    assert_eventually(true) { @entry.reload.meeting_transcript.voices_complete? }

    # On revient à la réunion, et la pastille suit — par la DIFFUSION : si le
    # compte bouge, c'est que la boucle entière a tourné.
    js_click "[data-testid=transcript-voices-back]"
    assert_selector "[data-testid=transcript-voices]", text: "Voix attribuées · 2/2", wait: ATTENTE_SERVEUR

    # ISC-824 — le transcript se lit réplique par réplique, voix NOMMÉES.
    js_click "[data-testid=transcript-open]"
    assert_selector "dialog[data-testid=transcript-modal][open]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=transcript-lines] li", count: 3
    assert_selector "[data-testid=transcript-speaker]", text: @orga.display_name
    assert_selector "[data-testid=transcript-speaker]", text: @lecteur.display_name
    assert_selector "[data-testid=transcript-lines]", text: /2 400 € posé/
    screenshot_fullpage("reunions-t7-modale-transcript")
  end

  test "une voix connue arrive PRÉ-ATTRIBUÉE, badgée « reconnue » — et reste corrigeable" do
    transcript = MeetingTranscript.deposer_json!(entry: @entry, by: @orga, contenu: TRANSCRIPT.map(&:stringify_keys))
    transcript.update!(source: "server", processing_seconds: 11_280, duration_seconds: 18_720)
    VoicePrint.enroll!(user: @orga, hub: @hub, embedding: [ 1.0, 0.2, 0.1, 0.0 ])
    transcript.speakers.first.update!(embedding: [ 0.98, 0.25, 0.12, 0.02 ])
    transcript.speakers.first.pre_attribuer!(among: [ @orga.id, @lecteur.id ])

    sign_in_as @lecteur
    visit schedule_entry_path(@recording)

    # La pastille du serveur porte le temps de traitement (mockup Après).
    assert_selector "[data-testid=transcript-status]", text: "transcrit sur le serveur · 3 h 08", wait: ATTENTE_SERVEUR

    js_click "[data-testid=transcript-voices]"
    assert_selector "[data-testid=transcript-voices-page]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=transcript-voice-name]", text: "Voix A"
    assert_selector "[data-testid=transcript-voice-recognized]", text: "reconnue"
    assert_equal "user:#{@orga.id}", find("[data-testid=transcript-voice-row][data-voice-label=speaker_0] select").value
    screenshot_fullpage("reunions-t7-ecran-voix-reconnue")

    # D16 — la correction humaine reste possible, et c'est elle qui tranche.
    # Elle part toute seule (#1109, ISC-1019) : plus de bouton d'envoi.
    voix = transcript.speakers.first
    js_fill "voices[#{voix.id}]", "user:#{@lecteur.id}"
    assert_selector "[data-testid=transcript-voice-state][data-voice-label=speaker_0]",
                    text: "enregistré", wait: ATTENTE_SERVEUR
    assert_eventually(@lecteur.id) { voix.reload.user_id }
  end
  # #1075 — un échec NOMMÉ, dans un vrai navigateur, aux deux largeurs.
  #
  # C'est le banc qui manquait le 2026-09-03, quand Michael s'est retrouvé
  # devant « la transcription a échoué » sans rien de plus. La phrase du code
  # d'erreur se lit à l'écran, l'invitation à relancer vient APRÈS elle, et le
  # détail technique — la sortie brute de ffmpeg — n'est offert qu'à l'admin.
  test "un échec dit ce qui a raté, et la trace serveur reste aux admins (#1075)" do
    transcript = MeetingTranscript.create!(schedule_entry: @entry, created_by: @orga)
    transcript.mark_failed!("ffmpeg_failed", "moov atom not found; invalid data found when processing input")

    sign_in_as @orga
    visit schedule_entry_path(@recording)

    assert_text I18n.t("meeting_transcript.echec.ffmpeg_failed")
    assert_text I18n.t("meeting_transcript.echec_hint")
    assert_selector "[data-testid=transcript-error-detail]"
    # La section vit bas dans la page : sans ce cadrage, la capture photographie
    # l'en-tête de la réunion et ne prouve rien de ce que la PR livre.
    cadrer_sur_le_transcript!
    screenshot_responsive("1075-echec-nomme")

    # Le membre simple : la phrase oui, la trace non.
    sign_in_as @lecteur
    visit schedule_entry_path(@recording)
    assert_text I18n.t("meeting_transcript.echec.ffmpeg_failed")
    assert_no_selector "[data-testid=transcript-error-detail]"
    assert_no_text "moov atom not found"
    cadrer_sur_le_transcript!
    screenshot_responsive("1075-echec-membre")
  end
  private

  # Le détail replié s'ouvre aussi : une capture d'un `<details>` fermé ne
  # montrerait pas la trace qu'on prétend réserver aux admins.
  def cadrer_sur_le_transcript!
    page.execute_script(<<~JS)
      const d = document.querySelector('[data-testid=transcript-error-detail]')
      if (d) d.open = true
      document.querySelector('[data-testid=meeting-transcript-section]')
              .scrollIntoView({ block: 'center' })
    JS
  end
end
