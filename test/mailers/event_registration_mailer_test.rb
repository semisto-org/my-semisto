require "test_helper"

class EventRegistrationMailerTest < ActionMailer::TestCase
  setup do
    user = users(:one)
    project = Project.create!(hub: hubs(:wallonie), name: "Chantiers", kind: "circle", creator: user, access: "all_access")
    schedule = project.install_tool!(kind: "schedule", name: "Agenda", creator: user).root_recording
    recording = Recording.compose!(bucket: project, creator: user, parent: schedule,
                                   recordable: ScheduleEntry.new(starts_at: 10.days.from_now.change(hour: 9),
                                                                 location: "Rue du Bois 1, 5530 Yvoir",
                                                                 packing_list: [ "Gants" ]),
                                   title: "Chantier participatif")
    @form = recording.recordable.create_registration_form!(enabled: true, practical_info: "<p>Bottes conseillées</p>")
    @reg = @form.registrations.create!(first_name: "Marie", last_name: "Curie", email: "marie@example.org")
  end

  test "confirmation : infos pratiques, itinéraire, agenda et désinscription" do
    mail = EventRegistrationMailer.confirmation(@reg)
    assert_equal [ "marie@example.org" ], mail.to
    assert_equal "Inscription confirmée : Chantier participatif", mail.subject
    html = mail.html_part.body.to_s
    assert_includes html, "Bottes conseillées"
    assert_includes html, "Gants"
    assert_includes html, "waze.com/ul?q=Rue%20du%20Bois"
    assert_includes html, "/event-registrations/#{@reg.token}/cancel"
    assert_includes mail.text_part.body.to_s, "google.com/maps"
    mail.deliver_now
    assert @reg.reload.confirmation_sent_at
  end

  test "pas de confirmation à une inscription annulée" do
    @reg.cancel!
    assert_nil EventRegistrationMailer.confirmation(@reg).message.to
  end
end
