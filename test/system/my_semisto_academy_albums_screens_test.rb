require "application_system_test_case"

# Retour Michael 2026-07-11 — captures PR des écrans touchés par les albums photos
# Academy : (1) la fiche portail avec le lien « Album photos de la formation »,
# (2) la liste des activités avec les badges docs + Photos sur les cartes.
class MySemistoAcademyAlbumsScreensTest < ApplicationSystemTestCase
  include PortalInSystemBench
  setup do
    @user = users(:one)
    @hub  = @user.memberships.order(:created_at, :id).first.hub

    @member = Member.create!(email: "membre.albums@example.com", name: "Léa Martin", locale: "fr",
                             portal_enabled: true, portal_enabled_at: Time.current)
    @member.member_enrollments.create!(hub: @hub) # gate ASBL #355 (#696)

    @activity = Project.create!(hub: @hub, name: "Design de jardin-forêt", kind: "academy", creator: @user,
      academy_status: "confirmed", starts_on: 2.days.from_now.to_date, ends_on: 30.days.from_now.to_date,
      photo_album_url: "https://photos.app.goo.gl/formation-demo")
    add_session(@activity, "Atelier design", 2.days.from_now.change(hour: 10), 2.days.from_now.change(hour: 17),
                meeting_point: "Les 4 Sources", photo_album_url: "https://photos.app.goo.gl/seance-demo")
    add_document(@activity, "Guide du participant.pdf")
    enroll(@activity, @member)

    # Seconde activité SANS album ni document : contraste visuel sur la liste.
    @without_album = Project.create!(hub: @hub, name: "Greffe de printemps", kind: "academy", creator: @user,
      academy_status: "planned", starts_on: 15.days.from_now.to_date, ends_on: 16.days.from_now.to_date)
    enroll(@without_album, @member)
  end

  def add_session(activity, title, starts_at, ends_at, **attrs)
    schedule = (activity.tools.find_by(kind: "schedule") ||
                activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user)).root_recording
    Recording.compose!(bucket: activity, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at, **attrs), title: title)
  end

  def add_document(activity, name)
    doc = TrainingDocument.new(name: name, uploaded_by: "team", uploaded_at: Time.current)
    doc.file.attach(io: StringIO.new("%PDF-1.4 demo"), filename: name, content_type: "application/pdf")
    Recording.compose!(bucket: activity, creator: @user, recordable: doc, title: name)
  end

  def enroll(activity, member)
    list = (activity.tools.find_by(kind: "participant_list") ||
            activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user)).root_recording
    contact = Contact.find_or_create_by!(hub: activity.hub, member: member) do |c|
      c.kind = "person"
      c.first_name = "Léa"
      c.last_name = "Martin"
      c.email = member.email
    end
    Recording.compose!(bucket: activity, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, status: "registered"), title: contact.display_name)
  end

  def freeze_animations
    page.execute_script('const s=document.createElement("style");s.innerHTML="*,*::before,*::after{animation:none!important;transition:none!important}";document.head.appendChild(s);')
  end

  def capture(name)
    dir = Rails.root.join("tmp", "agent-screens")
    FileUtils.mkdir_p(dir)
    path = dir.join("#{name}.png").to_s
    page.save_screenshot(path)
    path
  end

  test "la fiche portail montre le lien album de la formation (capture)" do
    visit my_semisto_verify_path(token: MySemisto::Token.login_link(@member))
    visit my_semisto_activity_path(@activity.id)
    assert_selector "[data-testid=activity-album]", text: I18n.t("my_semisto.academy.activity_album")
    freeze_animations
    capture "academy-albums-fiche-desktop"
  end

  test "la liste porte les badges docs et Photos sur les cartes (capture)" do
    visit my_semisto_verify_path(token: MySemisto::Token.login_link(@member))
    visit my_semisto_academy_path
    assert_selector "[data-testid=activity-album-badge]", count: 1
    assert_selector "[data-testid=activity-doc-count]", count: 1
    freeze_animations
    capture "academy-albums-liste-desktop"
  end
end
