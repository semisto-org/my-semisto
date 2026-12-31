require "test_helper"

# ISC-1091 (#1173) — « REGÉNÉRER LE RÉSUMÉ », le job.
#
# AUCUN APPEL RÉSEAU : `NovaBrain.respond` est remplacé le temps du bloc (même
# parade que `meeting_minutes_job_test`). Ce qu'on prouve ici tient en trois
# phrases : il ne part QUE s'il y a un compte rendu, il ne LIT que ce compte
# rendu, et il n'écrit QUE le résumé — jamais le compte rendu, qui peut être
# celui d'un humain.
class MeetingRecapSummaryJobTest < ActiveSupport::TestCase
  ANSWER = <<~REPONSE.freeze
    === RÉSUMÉ ===
    La réunion a fait le point sur le cursus et calé le déménagement de la pépinière sur octobre.

    Reste ouvert le choix de l'installateur.
  REPONSE

  setup do
    @organizer = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 17)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])
  end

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

  def regenerate! = MeetingRecapSummaryJob.perform_now(@entry.id, @organizer.id)

  test "le résumé est écrit à partir du compte rendu, qui n'est PAS touché" do
    @entry.write_minutes_by_hand!(@organizer, "<p>Compte rendu écrit à la main par Maëlle.</p>")
    received = {}

    with_nova(capture: received) { regenerate! }
    @entry.reload

    assert_includes received[:prompt], "Compte rendu écrit à la main par Maëlle."
    assert_includes @entry.recap_summary, "a fait le point sur le cursus"
    assert_not_nil @entry.recap_summary_at
    assert_includes @entry.minutes.body.to_plain_text, "écrit à la main par Maëlle",
                    "ce chemin ne réécrit JAMAIS le compte rendu"
  end

  test "sans compte rendu, le job ne demande rien à Nova" do
    appele = false
    original = NovaBrain.method(:respond)
    NovaBrain.define_singleton_method(:respond) { |**| appele = true }
    begin
      regenerate!
    ensure
      NovaBrain.define_singleton_method(:respond, original)
    end

    assert_not appele, "résumer le vide n'a pas de sens, et un appel de modèle coûte"
    assert_nil @entry.reload.recap_summary
  end

  test "une réponse sans marqueur n'efface pas le résumé précédent" do
    @entry.write_minutes_by_hand!(@organizer, "<p>Un compte rendu.</p>")
    @entry.write_recap_summary!("Le résumé d'avant.")

    with_nova("Je n'ai pas compris la demande.") { regenerate! }

    assert_equal "Le résumé d'avant.", @entry.reload.recap_summary
  end

  test "un événement disparu ne fait pas tomber le job" do
    id = @entry.id
    @recording.destroy!
    assert_nothing_raised { MeetingRecapSummaryJob.perform_now(id, @organizer.id) }
  end
end
