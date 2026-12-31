require "test_helper"

# T9 Réunions (ISC-821, #997) — LE LIEN DE VISIO, au modèle.
#
# La garde vit ici et pas au contrôleur : l'écran, l'API polymorphe et la
# console passent tous par `create_meeting_link!` (règle spine). Google est
# TOUJOURS doublé — aucun test de ce dépôt n'appelle la vraie API.
class ScheduleEntryMeetingLinkTest < ActiveSupport::TestCase
  MEET = "https://meet.google.com/abc-defg-hij".freeze

  setup do
    @organizer = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @organizer, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 2.days.from_now,
                                                                  location: "Les 4 Sources — grande salle"),
                                    title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])
  end

  # ── La garde ────────────────────────────────────────────────────────────────

  test "une personne qui n'organise pas obtient aussi un lien (2026-11-03)" do
    refute @entry.organized_by?(@other_one)
    assert_equal MEET, with_google { @entry.create_meeting_link!(@other_one) }
    assert_equal MEET, @entry.reload.meeting_url
  end

  test "personne (pas d'utilisateur) n'obtient pas de lien non plus" do
    with_google do
      assert_raises(ScheduleEntry::NotOrganizerError) { @entry.create_meeting_link!(nil) }
    end
  end

  test "le créateur obtient un lien même quand d'autres sont organisateurs" do
    @entry.designate_organizers!([ @other_one.id ])
    refute @entry.organized_by?(@organizer), "le créateur ne mène pas la réunion"

    assert_equal MEET, with_google { @entry.create_meeting_link!(@organizer) }
    assert_equal MEET, @entry.reload.meeting_url
  end

  test "un admin du hub obtient un lien même sans être organisateur" do
    third_party = User.create!(email_address: "admin-visio@example.org", password: "password", full_name: "Ada Admin")
    Membership.create!(user: third_party, hub: @hub, role: "admin")

    assert_equal MEET, with_google { @entry.create_meeting_link!(third_party) }
  end

  # ── Le geste ────────────────────────────────────────────────────────────────

  test "un organisateur obtient un lien, posé dans le lieu à côté de la salle" do
    url = with_google { @entry.create_meeting_link!(@organizer) }

    assert_equal MEET, url
    @entry.reload
    assert_equal "Les 4 Sources — grande salle · #{MEET}", @entry.location
    # Et c'est bien ce que toute l'app lit déjà comme « le lien de la visio ».
    assert_equal MEET, @entry.meeting_url
  end

  test "sans lieu renseigné, le lien s'installe seul — pas de séparateur orphelin" do
    @entry.update!(location: nil)
    with_google { @entry.create_meeting_link!(@organizer) }
    assert_equal MEET, @entry.reload.location
  end

  # ── Jamais un second lien par accident ──────────────────────────────────────

  test "un lien déjà là : le geste REFUSE, et le lien d'origine survit" do
    @entry.update!(location: "Salle du bas · https://meet.google.com/deja-la-xxx")

    with_google do
      assert_raises(ScheduleEntry::MeetingLinkError) { @entry.create_meeting_link!(@organizer) }
    end
    assert_equal "Salle du bas · https://meet.google.com/deja-la-xxx", @entry.reload.location
  end

  test "un lien saisi À LA MAIN compte comme un lien — la saisie manuelle n'est jamais piétinée" do
    @entry.update!(location: "https://us02web.zoom.us/j/123456789")

    with_google do
      assert_raises(ScheduleEntry::MeetingLinkError) { @entry.create_meeting_link!(@organizer) }
    end
    assert_equal "https://us02web.zoom.us/j/123456789", @entry.reload.location
  end

  test "un lien dans les NOTES compte aussi : `meeting_url` est la seule vérité" do
    @entry.update!(notes: "<div>Le lien : https://meet.google.com/dans-les-notes</div>")

    with_google do
      assert_raises(ScheduleEntry::MeetingLinkError) { @entry.create_meeting_link!(@organizer) }
    end
  end

  test "avec l'intention EXPLICITE, le lien est REMPLACÉ — jamais doublé" do
    @entry.update!(location: "Salle du bas · https://meet.google.com/deja-la-xxx")

    with_google { @entry.create_meeting_link!(@organizer, force: true) }

    assert_equal "Salle du bas · #{MEET}", @entry.reload.location
    assert_equal 1, @entry.location.scan("meet.google.com").size, "un seul lien, jamais deux"
  end

  # ── Google absent : l'erreur remonte NOMMÉE, et rien n'est écrit ────────────

  test "Google pas configuré : l'erreur nomme le manque, et le lieu ne bouge pas" do
    stub_singleton(GoogleMeet, :creer_espace!, -> { raise GoogleMeet::NotConfigured, [ "jeton de rafraîchissement (GOOGLE_MEET_REFRESH_TOKEN)" ] }) do
      error = assert_raises(GoogleMeet::NotConfigured) { @entry.create_meeting_link!(@organizer) }
      assert_equal [ "jeton de rafraîchissement (GOOGLE_MEET_REFRESH_TOKEN)" ], error.missing
    end
    assert_equal "Les 4 Sources — grande salle", @entry.reload.location
  end

  private

  # Google DOUBLÉ, toujours : une seule porte à doubler, parce qu'il n'y a
  # qu'une seule porte (`GoogleMeet.creer_espace!`).
  def with_google(url = MEET, &block)
    stub_singleton(GoogleMeet, :creer_espace!, -> { url }, &block)
  end
end
