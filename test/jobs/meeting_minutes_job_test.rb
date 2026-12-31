require "test_helper"

# T8 Réunions (ISC-815/831/832) — le job qui fait rédiger le compte rendu.
#
# AUCUN APPEL RÉSEAU : `NovaBrain.respond` est remplacé le temps du bloc (même
# parade que `nova_comment_reply_job_test`). Ce qu'on prouve ici est tout ce qui
# n'est pas le modèle d'IA : la matière donnée, le gabarit choisi, l'écriture
# signée Nova, la protection d'un CR humain, la rejouabilité, les suggestions.
class MeetingMinutesJobTest < ActiveSupport::TestCase
  include ActionCable::TestHelper
  include ActiveJob::TestHelper

  ANSWER = <<~REPONSE.freeze
    === COMPTE RENDU ===
    ## L'essentiel
    - Le cursus tient sa promesse.
    - Le déménagement est calé sur octobre.

    ## Décisions
    - Un second devis sera demandé avant signature.

    === RÉSUMÉ ===
    Le Semisto Day d'automne a fait le point sur le cursus, qui tient sa promesse avec quatorze
    inscrits, et sur le déménagement de la pépinière, désormais calé sur octobre.

    Reste ouvert le choix de l'installateur : un second devis sera demandé avant toute signature.

    === ACTIONS OUBLIÉES ===
    - Relancer la coopérative de Ciney | « on rappelle Ciney lundi »
    - Prévenir les stagiaires du chantier | « il faudra les prévenir »
  REPONSE

  setup do
    @organizer = users(:one)
    @member = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @member ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 17)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])
    @entry.designate_participants!([ @organizer.id, @member.id ])
    @entry.start_meeting!(@organizer)
    @entry.end_meeting!(@organizer)
  end

  # Remplace `NovaBrain.respond` pour la durée du bloc — jamais d'appel réel.
  # `capture` recueille les kwargs reçus : c'est ainsi qu'on prouve le prompt.
  def with_nova(answer = ANSWER, capture: nil)
    original = NovaBrain.method(:respond)
    NovaBrain.define_singleton_method(:respond) do |**kwargs|
      capture&.replace(kwargs)
      answer
    end
    yield
  ensure
    NovaBrain.define_singleton_method(:respond, original)
  end

  def write_minutes! = MeetingMinutesJob.perform_now(@entry.id, @organizer.id)

  # ── L'écriture, signée Nova ────────────────────────────────────────────────

  test "le compte rendu atterrit dans minutes, badgé Nova et horodaté" do
    with_nova { write_minutes! }
    @entry.reload

    assert @entry.minutes?, "l'icône calendrier ISC-445 s'allume"
    assert @entry.nova_minutes?, "le badge « Rédigé par Nova » s'allume"
    assert_not_nil @entry.nova_minutes_at
    assert_includes @entry.minutes.body.to_html, "Le cursus tient sa promesse"
    assert_includes @entry.minutes.body.to_html, "<h2>L'essentiel</h2>"
    refute_includes @entry.minutes.body.to_plain_text, "ACTIONS OUBLIÉES",
                    "la section des oublis ne fuit pas dans le compte rendu"
  end

  # ── Une réponse vide n'est pas un compte rendu (réunion 10537, 2026-12-16) ──

  test "la rédaction demande le budget long : plafond de tokens, effort moyen, délai de rédaction" do
    received = {}
    with_nova(capture: received) { write_minutes! }

    assert_equal NovaBrain::MAX_TOKENS_CEILING, received[:max_tokens]
    assert_equal "medium", received[:effort]
    assert_equal NovaBrain::DRAFTING_READ_TIMEOUT, received[:read_timeout]
  end

  [ NovaBrain::EMPTY_REPLY, NovaBrain::OUT_OF_TURNS, NovaBrain::PLACEHOLDER,
    I18n.t("nova.failure.generic"), "=== COMPTE RENDU ===\n…\n=== RÉSUMÉ ===\n" ].each_with_index do |empty, i|
    test "une non-réponse de Nova n'écrase pas le compte rendu et lève (#{i})" do
      with_nova { write_minutes! }
      before = @entry.reload.minutes.body.to_html

      assert_raises(MeetingMinutesJob::NoMinutes) { with_nova(empty) { write_minutes! } }
      assert_equal before, @entry.reload.minutes.body.to_html, "le compte rendu précédent reste en place"
      refute_includes @entry.minutes.body.to_plain_text, "…"
    end
  end

  # ── SUR QUOI Nova a rédigé (Michael, 2026-10-26) ────────────────────────────

  test "les sources du compte rendu sont figées à la rédaction : notes par point, pas d'audio" do
    noté = @entry.agenda_items.create!(kind: "point", title: "Parcelle sud", position: 0)
    @entry.agenda_items.create!(kind: "point", title: "Budget", position: 1)
    @entry.agenda_items.create!(kind: "pause", position: 2)
    Current.user = @member
    noté.create_note!(body: "<p>Second devis à demander.</p>")
    @entry.meeting_notes.create!(user: @member, body: "<p>Mes notes.</p>")
    Current.user = nil

    with_nova { write_minutes! }
    sources = @entry.reload.nova_minutes_sources

    assert_equal false, sources["audio"]
    assert_nil sources["transcript"], "aucune retranscription : c'est l'information"
    assert_equal [ [ "Parcelle sud", true ], [ "Budget", false ] ],
                 sources["points"].map { |p| [ p["title"], p["note"] ] }, "les pauses ne sont pas des points"
    assert_equal [ @member.display_name ], sources["notes_by"]
  end

  test "une retranscription de l'audio est notée comme telle" do
    MeetingTranscript.create!(schedule_entry: @entry, created_by: @organizer, source: "server", status: "ready",
                              lines: [ { "speaker" => "A", "text" => "Bonjour." }, { "speaker" => "B", "text" => "On commence." } ])

    with_nova { write_minutes! }
    sources = @entry.reload.nova_minutes_sources

    assert_equal true, sources["audio"]
    assert_equal({ "source" => "server", "lines" => 2 }, sources["transcript"])
  end

  test "une retouche à la main est signée, et le compte rendu reste attribué à Nova" do
    with_nova { write_minutes! }
    @entry.reload
    @entry.write_minutes_by_hand!(@member, @entry.minutes.body.to_html)
    assert_nil @entry.reload.minutes_edited_at, "enregistrer sans rien changer ne signe rien"

    @entry.write_minutes_by_hand!(@member, "<p>Le cursus tient sa promesse, avec 19 inscrits.</p>")
    @entry.reload
    assert_equal @member, @entry.minutes_edited_by
    assert @entry.nova_minutes_retouched?
    refute @entry.nova_minutes?, "la retouche reste protégée contre un nouveau passage de Nova"
  end

  # ── LE RÉSUMÉ NARRATIF (ISC-1091, #1173) ───────────────────────────────────

  test "ISC-1091 — le MÊME appel produit le résumé narratif, stocké sur l'événement" do
    received = {}
    with_nova(capture: received) { write_minutes! }
    @entry.reload

    assert_includes received[:prompt], "=== RÉSUMÉ ===", "la demande porte bien les trois sections"
    assert_not_nil @entry.recap_summary_at
    assert_includes @entry.recap_summary, "a fait le point sur le cursus"
    assert_includes @entry.recap_summary, "un second devis sera demandé"
    refute_includes @entry.recap_summary, "ACTIONS OUBLIÉES"
    refute_includes @entry.minutes.body.to_plain_text, "a fait le point sur le cursus",
                    "le résumé ne fuit pas dans le compte rendu"
  end

  test "ISC-1091 — re-rédiger le compte rendu REGÉNÈRE le résumé" do
    with_nova { write_minutes! }
    first = @entry.reload.recap_summary

    other = ANSWER.sub("a fait le point sur le cursus", "a d'abord réglé la question de l'eau")
    with_nova(other) { write_minutes! }

    assert_not_equal first, @entry.reload.recap_summary
    assert_includes @entry.recap_summary, "la question de l'eau"
  end

  test "ISC-1091 — une réponse SANS section résumé n'efface pas celui d'avant" do
    with_nova { write_minutes! }
    guard = @entry.reload.recap_summary
    assert_predicate guard, :present?

    without_summary = ANSWER.sub(/=== RÉSUMÉ ===.*?(?==== ACTIONS)/m, "")
    with_nova(without_summary) { write_minutes! }

    assert_equal guard, @entry.reload.recap_summary,
                 "Nova qui oublie son marqueur ne doit pas effacer le travail de la rédaction d'avant"
  end

  test "l'écriture est attribuée à Nova dans l'activité, jamais au demandeur" do
    with_nova { write_minutes! }
    event = Event.where(target: @recording, action: "minutes_written").last

    assert_not_nil event
    assert_equal User.nova, event.actor
  end

  # ── Le gabarit (ISC-835) ───────────────────────────────────────────────────

  test "le gabarit du type prime sur celui du hub, et son titre est recopié" do
    type = @hub.meeting_types.create!(name: "Semisto Day")
    @entry.update!(meeting_type: type)
    NovaSkill.create!(hub: @hub, title: "Compte rendu Semisto", kind: NovaSkill::MINUTES_TEMPLATE,
                      body: "## Plan du hub")
    NovaSkill.create!(hub: @hub, title: "Compte rendu Semisto Day", kind: NovaSkill::MINUTES_TEMPLATE,
                      meeting_type: type, body: "## Plan du Semisto Day")

    received = {}
    with_nova(capture: received) { write_minutes! }

    assert_includes received[:prompt], "## Plan du Semisto Day"
    refute_includes received[:prompt], "## Plan du hub"
    assert_equal "Compte rendu Semisto Day", @entry.reload.nova_minutes_template
  end

  test "sans gabarit écrit, le plan par défaut part quand même — et rien n'est annoncé" do
    received = {}
    with_nova(capture: received) { write_minutes! }

    assert_includes received[:prompt], "L'essentiel"
    assert_nil @entry.reload.nova_minutes_template
  end

  test "la matière de la réunion voyage dans le prompt" do
    @entry.agenda_items.create!(kind: "point", title: "Parcelle sud", position: 0)
    @entry.meeting_actions.create!(body: "Recompter la caisse", created_by: @member)

    received = {}
    with_nova(capture: received) { write_minutes! }

    assert_includes received[:prompt], "Point : Parcelle sud"
    assert_includes received[:prompt], "Recompter la caisse"
    assert_equal User.nova, received[:actor], "l'écriture est celle de Nova"
    assert_equal @organizer, received[:triggered_by], "la dépense est imputée au demandeur"
  end

  # ── Rejouable, et protecteur ───────────────────────────────────────────────

  test "re-rédiger remplace le compte rendu précédent de Nova" do
    with_nova { write_minutes! }
    first = @entry.reload.minutes.body.to_plain_text

    second = ANSWER.sub("Le cursus tient sa promesse.", "Le cursus dépasse la promesse.")
    with_nova(second) { write_minutes! }

    refute_equal first, @entry.reload.minutes.body.to_plain_text
    assert_includes @entry.minutes.body.to_plain_text, "dépasse la promesse"
    assert @entry.nova_minutes?
  end

  test "un compte rendu écrit à la main ne se remplace pas sans confirmation" do
    @entry.update!(minutes: "<p>Compte rendu tapé par Michael.</p>")

    assert @entry.minutes_written_by_hand?
    assert_raises(ScheduleEntry::MinutesOverwriteError) { @entry.request_minutes!(@organizer) }
    assert_includes @entry.reload.minutes.body.to_plain_text, "tapé par Michael"

    # Avec l'acquittement de la modale, le geste passe.
    assert_enqueued_with(job: MeetingMinutesJob) { @entry.request_minutes!(@organizer, force: true) }
  end

  test "une retouche humaine d'un compte rendu de Nova le rend protégé à son tour" do
    with_nova { write_minutes! }
    assert @entry.reload.nova_minutes?

    @entry.update!(minutes: "#{@entry.minutes.body.to_html}<p>Deux chiffres corrigés à la main.</p>")

    refute @entry.reload.nova_minutes?, "le badge s'éteint : ce n'est plus le texte de Nova"
    assert @entry.minutes_written_by_hand?
    assert_raises(ScheduleEntry::MinutesOverwriteError) { @entry.request_minutes!(@organizer) }
  end

  # ── Les gardes de la demande (règle spine) ─────────────────────────────────

  # Michael, 2026-11-10 : il avait déposé le transcript et attribué les voix
  # d'une réunion organisée par un autre, et ne pouvait pas demander à Nova.
  test "un participant désigné demande la rédaction, même sans organiser" do
    refute @entry.organized_by?(@member)
    assert @entry.minutes_requestable_by?(@member)
    assert_enqueued_with(job: MeetingMinutesJob) { @entry.request_minutes!(@member) }
  end

  test "un admin du hub demande la rédaction quand un autre organise" do
    @entry.designate_organizers!([ @member.id ])
    @entry.designate_participants!([ @member.id ])
    refute @entry.organized_by?(@organizer)
    assert_enqueued_with(job: MeetingMinutesJob) { @entry.request_minutes!(@organizer) }
  end

  test "un membre qui n'organise ni ne participe ne demande pas la rédaction" do
    @entry.designate_participants!([ @organizer.id ])
    refute @entry.minutes_requestable_by?(@member)
    assert_raises(ScheduleEntry::NotOrganizerError) { @entry.request_minutes!(@member) }
  end

  test "personne ne demande la rédaction d'un événement annulé" do
    @entry.update_columns(cancelled_at: Time.current)
    refute @entry.minutes_requestable_by?(@organizer)
    refute @entry.minutes_requestable_by?(@member)
  end

  test "rien à rédiger tant que la réunion n'est pas terminée" do
    @entry.update_columns(meeting_started_at: nil, meeting_ended_at: nil)
    assert_raises(ScheduleEntry::MeetingStateError) { @entry.request_minutes!(@organizer) }
  end

  test "le job ne fait rien sur une réunion pas terminée" do
    @entry.update_columns(meeting_ended_at: nil)
    with_nova { write_minutes! }
    refute @entry.reload.minutes?
  end

  # ── Les actions oubliées (ISC-831) ─────────────────────────────────────────

  test "les engagements non notés deviennent des SUGGESTIONS, jamais des actions" do
    with_nova { write_minutes! }

    suggestions = @entry.meeting_action_suggestions.pending.to_a
    assert_equal 2, suggestions.size
    assert_equal "Relancer la coopérative de Ciney", suggestions.first.body
    assert_equal "« on rappelle Ciney lundi »", suggestions.first.quote
    assert_equal 0, @entry.meeting_actions.count, "rien ne rejoint le relevé tout seul"
  end

  test "une suggestion déjà présente au relevé n'est pas reproposée" do
    @entry.meeting_actions.create!(body: "Relancer la coopérative de Ciney", created_by: @member)
    with_nova { write_minutes! }

    body = @entry.meeting_action_suggestions.pending.pluck(:body)
    refute_includes body, "Relancer la coopérative de Ciney"
    assert_includes body, "Prévenir les stagiaires du chantier"
  end

  test "re-rédiger renouvelle les suggestions en attente et respecte celles déjà tranchées" do
    with_nova { write_minutes! }
    accepted = @entry.meeting_action_suggestions.pending.first
    accepted.accept!(by: @organizer)

    with_nova { write_minutes! }

    assert accepted.reload.accepted?, "une décision humaine ne se réécrit pas"
    assert_equal 1, @entry.meeting_action_suggestions.pending.count,
                 "l'autre suggestion est renouvelée, pas dupliquée"
  end

  test "« aucune » n'invente pas de suggestion" do
    with_nova("#{MeetingMinutes::MINUTES_MARKER}\n## L'essentiel\n- Rien.\n\n#{MeetingMinutes::OMISSIONS_MARKER}\naucune\n") { write_minutes! }
    assert_equal 0, @entry.meeting_action_suggestions.count
  end

  # ── L'acceptation (ISC-831) ────────────────────────────────────────────────

  test "accepter une suggestion crée une vraie action du relevé, signée Nova" do
    with_nova { write_minutes! }
    suggestion = @entry.meeting_action_suggestions.pending.first

    action = suggestion.accept!(by: @member)

    assert_equal "Relancer la coopérative de Ciney", action.body
    assert_equal User.nova, action.created_by, "le texte est de Nova, l'app le signe Nova"
    assert action.open?
    assert suggestion.reload.accepted?
    assert_equal @member, suggestion.resolved_by, "qui a engagé reste lisible"
    assert_equal action, suggestion.meeting_action
    assert_raises(MeetingActionSuggestion::AlreadyResolved) { suggestion.accept!(by: @member) }
  end

  test "écarter une suggestion la retire sans rien créer" do
    with_nova { write_minutes! }
    suggestion = @entry.meeting_action_suggestions.pending.first

    suggestion.dismiss!(by: @member)

    assert suggestion.reload.dismissed?
    assert_equal 0, @entry.meeting_actions.count
    assert_raises(MeetingActionSuggestion::AlreadyResolved) { suggestion.dismiss!(by: @member) }
  end

  # ── La diffusion (ISC-832) ─────────────────────────────────────────────────

  test "le compte rendu prêt prévient les participants, absents compris" do
    with_nova { write_minutes! }

    notif = Notification.where(recording: @recording, kind: "meeting_minutes").to_a
    assert_equal [ @member, @organizer ].map(&:id).sort, notif.map(&:recipient_id).sort
    assert_equal [ User.nova.id ], notif.map(&:actor_id).uniq
  end

  test "la carte du compte rendu se propage en direct sur la page" do
    stream = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :minutes ])
    with_nova do
      assert_broadcasts(stream, 2) { write_minutes! } # la carte, puis les suggestions
    end
  end
end
