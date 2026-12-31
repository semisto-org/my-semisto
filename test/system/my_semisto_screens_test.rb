require "application_system_test_case"

# ISC-263/264/265/271 — captures PR des écrans lecture du portail avec données
# réalistes : accueil (4 cartes + wallet factice), liste Academy (3 sections),
# fiche activité (session vedette + infos pratiques + timeline).
class MySemistoScreensTest < ApplicationSystemTestCase
  include PortalInSystemBench
  setup do
    @user   = users(:one)
    @hub    = hubs(:wallonie)
    @member = Member.create!(email: "jeanne.portail@example.com", name: "Jeanne Roux", locale: "fr")
    @member.member_enrollments.create!(hub: hubs(:wallonie)) # gate ASBL #355 (#696)

    @in_progress = create_activity("Taille des fruitiers — hiver", "confirmed",
                                starts_on: Date.yesterday, ends_on: 12.days.from_now.to_date)
    add_session(@in_progress, "Atelier taille", 2.hours.ago, 3.hours.from_now,
                meeting_point: "Parking de la gare de Godinne",
                meals_info: "Repas bio partagé — auberge espagnole",
                accommodation_info: "Gîte des 4 Sources sur place",
                packing_list: "Bottes\nGants de taille\nCarnet")
    add_session(@in_progress, "Retour d'expérience", 12.days.from_now.change(hour: 9), 12.days.from_now.change(hour: 17))

    @upcoming = create_activity("Greffe de printemps", "confirmed",
                               starts_on: 3.weeks.from_now.to_date, ends_on: 3.weeks.from_now.to_date)
    add_session(@upcoming, "Journée greffe", 3.weeks.from_now.change(hour: 9), 3.weeks.from_now.change(hour: 17))

    @past = create_activity("Initiation forêt comestible", "done",
                              starts_on: 3.months.ago.to_date, ends_on: 3.months.ago.to_date)
    add_session(@past, "Week-end découverte", 3.months.ago.change(hour: 9), 3.months.ago.change(hour: 17))

    [ @in_progress, @upcoming, @past ].each { |a| enroll(a) }
  end

  def create_activity(name, status, starts_on: nil, ends_on: nil)
    Project.create!(hub: @hub, name: name, kind: "academy", creator: @user,
                    academy_status: status, starts_on: starts_on, ends_on: ends_on)
  end

  def enroll(activity)
    list = (activity.tools.find_by(kind: "participant_list") ||
            activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user)).root_recording
    contact = Contact.find_or_create_by!(hub: activity.hub, member: @member) do |c|
      c.kind = "person"
      c.first_name = "Jeanne"
      c.last_name = "Roux"
      c.email = @member.email
    end
    Recording.compose!(bucket: activity, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, status: "registered"), title: contact.display_name)
  end

  def add_session(activity, title, starts_at, ends_at, **attrs)
    schedule = (activity.tools.find_by(kind: "schedule") ||
                activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user)).root_recording
    Recording.compose!(bucket: activity, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at, **attrs), title: title)
  end

  def sign_in_portal
    visit my_semisto_verify_path(token: MySemisto::Token.login_link(@member))
  end

  def freeze_animations
    page.execute_script(<<~JS)
      const style = document.createElement("style");
      style.innerHTML = "*, *::before, *::after { animation: none !important; transition: none !important; }";
      document.head.appendChild(style);
    JS
  end

  test "dashboard, academy list and activity page render with data and get captured" do
    sign_in_portal

    # L'accueil vivant (2026-11-04) : le salut, et le bocal pas encore ouvert.
    assert_selector "#accueil-salut", text: /Jeanne/
    assert_text I18n.t("my_semisto.wallet.balance")
    freeze_animations
    screenshot_responsive "my-semisto-accueil"

    # Wallet factice — la modal s'ouvre et se ferme.
    find("[aria-label='#{I18n.t("my_semisto.wallet.open_aria")}']").click
    assert_text I18n.t("my_semisto.wallet.modal_title")
    freeze_animations
    screenshot_responsive "my-semisto-wallet-modal"
    click_button I18n.t("my_semisto.wallet.close")
    assert_no_text I18n.t("my_semisto.wallet.modal_title")

    # Liste Academy — 3 sections.
    visit my_semisto_academy_path
    # Titres de section rendus en uppercase CSS → comparaison insensible à la casse.
    %w[ongoing upcoming past].each do |section|
      assert_text Regexp.new(Regexp.escape(I18n.t("my_semisto.academy.sections.#{section}")), Regexp::IGNORECASE)
    end
    freeze_animations
    screenshot_responsive "my-semisto-academy"

    # Fiche — session vedette en cours + infos pratiques + timeline.
    click_link "Taille des fruitiers — hiver"
    assert_text I18n.t("my_semisto.academy.countdown.ongoing")
    assert_text "Parking de la gare de Godinne"
    freeze_animations
    screenshot_responsive "my-semisto-fiche-activite"
  end

  # ISC-266/267 — fiche vue FORMATEUR : documents (session + généraux) + bloc upload.
  test "activity fiche with documents and the trainer upload block gets captured" do
    trainer_member = Member.create!(email: "formateur.portail@example.com", name: "Malik Formateur", locale: "fr")
    trainer_member.member_enrollments.create!(hub: hubs(:wallonie)) # gate ASBL #355 (#696)
    trainer_user = User.create!(email_address: trainer_member.email, full_name: "Malik Formateur",
                                kind: "human", member: trainer_member, password: "password")
    activity = create_activity("Design de jardin-forêt", "confirmed",
                               starts_on: Date.yesterday, ends_on: 20.days.from_now.to_date)
    activity.update!(facilitator_ids: [ Contact.for_user!(activity.hub, trainer_user).id ])
    session = add_session(activity, "Atelier design", 2.days.from_now.change(hour: 10),
                          2.days.from_now.change(hour: 17), meeting_point: "Les 4 Sources",
                          photo_album_url: "https://photos.app.goo.gl/demo")
    add_document(activity, "Guide du participant.pdf")
    add_document(activity, "Support atelier.pdf", schedule_entry: session.recordable)

    visit my_semisto_verify_path(token: MySemisto::Token.login_link(trainer_member))
    visit my_semisto_activity_path(activity.id)
    assert_selector "[data-testid=document-upload]"
    assert_text "Support atelier.pdf" # doc de session (le doc général est dans un bloc replié)
    assert_text I18n.t("my_semisto.academy.documents.general_count", count: 1)
    freeze_animations
    screenshot_responsive "my-semisto-fiche-docs"
  end

  # ISC-270/272/273 — fiche vue PARTICIPANT : formulaire d'avis (séance en cours) +
  # covoiturage rempli (mon trajet + 2 autres participants anonymisés).
  test "activity fiche with the feedback form and a filled carpooling section gets captured" do
    me = MySemisto::MemberParticipant.for(@member, @in_progress)
    me.update!(carpooling: "seeking", departure_city: "Yvoir", departure_postal_code: "5530")
    add_rider(@in_progress, first: "Amandine", last: "Dubois", email: "amandine@example.com",
              carpooling: "offering", city: "Namur", postal: "5000")
    add_rider(@in_progress, first: "Karim", last: "Benali", email: "karim@example.com",
              carpooling: "seeking", city: "Dinant", postal: "5500")

    sign_in_portal
    visit my_semisto_activity_path(@in_progress.id)
    assert_selector "[data-testid=feedback-form]"        # séance en cours → avis possible
    assert_selector "[data-testid=carpooling-drivers]"
    assert_selector "[data-testid=carpooling-seekers]"
    assert_text "Amandine" # conducteur anonymisé (prénom seul)
    assert_text "Karim"    # chercheur anonymisé
    freeze_animations
    screenshot_responsive "my-semisto-fiche-feedback-covoiturage"
  end

  def add_rider(activity, first:, last:, email:, carpooling:, city:, postal:)
    list = activity.tools.find_by(kind: "participant_list").root_recording
    contact = Contact.create!(hub: activity.hub, kind: "person", first_name: first, last_name: last, email: email)
    Recording.compose!(bucket: activity, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, status: "registered", carpooling: carpooling,
                                                   departure_city: city, departure_postal_code: postal, departure_country: "BE"),
                       title: contact.display_name)
  end

  def add_document(activity, name, schedule_entry: nil)
    doc = TrainingDocument.new(name: name, uploaded_by: "team", uploaded_at: Time.current, schedule_entry: schedule_entry)
    doc.file.attach(io: StringIO.new("%PDF-1.4 demo"), filename: name, content_type: "application/pdf")
    Recording.compose!(bucket: activity, creator: @user, recordable: doc, title: name)
  end
end
