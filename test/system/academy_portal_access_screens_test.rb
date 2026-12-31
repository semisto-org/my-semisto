require "application_system_test_case"

# Mandat Michael 2026-07-10 — captures PR des écrans TOUCHÉS par la remise en place
# des accès My Semisto accordés (access_contact_ids) : (1) la fiche Academio avec la
# section « Accès My Semisto », (2) une formation vue depuis le portail par un ACCÉDANT
# (organisateur/formateur non inscrit) — lecture seule, « comme si on était participant ».
class AcademyPortalAccessScreensTest < ApplicationSystemTestCase
  include PortalInSystemBench
  setup do
    @user = users(:one)
    @hub  = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    @activity = Project.create!(hub: @hub, name: "Design de jardin-forêt", kind: "academy", creator: @user,
      academy_status: "confirmed", registration_mode: "invite")
    @activity.project_memberships.create!(user: @user)
    add_session(@activity, "Atelier design", 2.days.from_now.change(hour: 10), 2.days.from_now.change(hour: 17),
                meeting_point: "Les 4 Sources", meals_info: "Repas bio partagé")
    add_document(@activity, "Guide du participant.pdf")

    # Les accédants : l'organisateur et le formateur (contacts du hub), posés dans
    # access_contact_ids. Le formateur a AUSSI un Member → il verra la fiche au portail.
    @organizer = @hub.contacts.create!(kind: "person", first_name: "Michaël", last_name: "Brasseur", email: "michael@example.org")
    @member_accessor = Member.create!(email: "eric.accedant@example.com", name: "Eric Renaux", locale: "fr",
                                      portal_enabled: true, portal_enabled_at: Time.current)
    @member_accessor.member_enrollments.create!(hub: @hub) # gate ASBL #355 (#696)
    @trainer = @hub.contacts.create!(kind: "person", member: @member_accessor,
                                       first_name: "Eric", last_name: "Renaux", email: @member_accessor.email)
    @activity.update!(access_contact_ids: [ @organizer.id, @trainer.id ])
  end

  def add_session(activity, title, starts_at, ends_at, **attrs)
    schedule = (activity.tools.find_by(kind: "schedule") ||
                activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user)).root_recording
    Recording.compose!(bucket: activity, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at, **attrs), title: title)
  end

  def add_document(activity, name, schedule_entry: nil)
    doc = TrainingDocument.new(name: name, uploaded_by: "team", uploaded_at: Time.current, schedule_entry: schedule_entry)
    doc.file.attach(io: StringIO.new("%PDF-1.4 demo"), filename: name, content_type: "application/pdf")
    Recording.compose!(bucket: activity, creator: @user, recordable: doc, title: name)
  end

  def freeze_animations
    page.execute_script('const s=document.createElement("style");s.innerHTML="*,*::before,*::after{animation:none!important;transition:none!important}";document.head.appendChild(s);')
  end

  test "une formation vue au portail par un accédant (lecture seule) (capture)" do
    visit my_semisto_verify_path(token: MySemisto::Token.login_link(@member_accessor))
    visit my_semisto_activity_path(@activity.id)
    assert_text "Design de jardin-forêt"
    assert_no_selector "[data-testid=document-upload]" # accédant = PAS d'upload formateur
    freeze_animations
    screenshot_responsive "academy-portal-access-portail-fiche"
  end
end
