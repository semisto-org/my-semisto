require "application_system_test_case"

# Captures de la passe design « calendrier » (basecamp-cdo). NON destiné au gate CI
# de parité : c'est un banc de capture (données riches, réalistes) pour juger et
# documenter les écrans retravaillés. Lancer explicitement :
#   bin/rails test test/system/calendar_polish_screens_test.rb
#
# `view: "calendar"` sur les visites du calendrier : #580 a renversé le défaut de
# l'outil — il s'ouvre sur l'AGENDA, comme le vrai Basecamp (VISUAL-SPEC.md §12), et
# la grille se demande. Ces tests mesurent la grille ; ils la nomment désormais.
class CalendarPolishScreensTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.member.update!(name: "Michael Brasseur")
    @hub = @user.memberships.order(:created_at, :id).first.hub

    # Quelques membres pour les avatars/chips participants.
    @members = [ @user ]
    [ [ "Maëlle Kalonji", "maelle@example.com", "#c2683a" ],
      [ "Mohammad Rafi", "mo@example.com", "#4a7c59" ],
      [ "Chloé Vasquez", "chloe@example.com", "#6b7fa8" ] ].each do |name, email, _|
      User.find_by(email_address: email)&.destroy
      Member.find_by(email: email)&.destroy
      u = User.create!(email_address: email, password: "password")
      u.member.update!(name: name)
      Membership.create!(user: u, hub: @hub)
      @members << u
    end

    # Projets variés (couleurs de pôle differentes) pour la sidebar et le codage couleur.
    @projects = {}
    [ [ "Cursus 2026-2027", "academy" ],
      [ "Jardin-forêt Gembloux", "design" ],
      [ "Pépinière-école", "circle" ],
      [ "Vie du collectif", "circle" ] ].each do |name, kind|
      p = Project.create!(hub: @hub, name: name, kind: kind, creator: @user)
      @members.each { |u| p.project_memberships.create!(user: u) }
      sched = p.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
      @projects[name] = { project: p, schedule: sched }
    end
    @schedule = @projects["Cursus 2026-2027"][:schedule]
  end

  def wait_for_stimulus(identifier, timeout: ATTENTE_SERVEUR)
    deadline = Time.now + timeout
    script = "!!(window.Stimulus && document.querySelector('[data-controller~=\"#{identifier}\"]') && " \
             "window.Stimulus.getControllerForElementAndIdentifier(document.querySelector('[data-controller~=\"#{identifier}\"]'), '#{identifier}'))"
    until page.evaluate_script(script)
      return false if Time.now > deadline
      sleep 0.1
    end
    true
  end

  def add(schedule, title:, starts_at:, ends_at: nil, all_day: false, location: nil, participants: [])
    entry = ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at, all_day: all_day, location: location)
    entry.participants = participants if participants.any?
    Recording.compose!(bucket: schedule.bucket, creator: @user, parent: schedule,
      recordable: entry, title: title)
  end

  test "captures des écrans calendrier" do
    m = Time.current.beginning_of_month
    cur = @projects["Cursus 2026-2027"][:schedule]
    des = @projects["Jardin-forêt Gembloux"][:schedule]
    pep = @projects["Pépinière-école"][:schedule]
    vie = @projects["Vie du collectif"][:schedule]

    add(cur, title: "Cours — Sols vivants & compagnonnage", starts_at: m.change(day: 3, hour: 9, min: 30), ends_at: m.change(day: 3, hour: 17), location: "Les 4 Sources", participants: @members)
    add(cur, title: "Visite de jardin-forêt", starts_at: m.change(day: 12, hour: 14), ends_at: m.change(day: 12, hour: 16, min: 30), participants: @members.first(2))
    add(cur, title: "Atelier greffe", starts_at: m.change(day: 12, hour: 10), participants: @members.first(3))
    add(des, title: "Relevé terrain Gembloux", starts_at: m.change(day: 5), all_day: true)
    add(des, title: "Chantier plantation", starts_at: m.change(day: 18), ends_at: m.change(day: 20), all_day: true, participants: @members.first(3))
    add(des, title: "Rendu plan de masse", starts_at: m.change(day: 24, hour: 11))
    add(pep, title: "Semis de printemps", starts_at: m.change(day: 8, hour: 8, min: 30), ends_at: m.change(day: 8, hour: 12))
    add(pep, title: "Bouturage", starts_at: m.change(day: 12, hour: 16))
    add(pep, title: "Marché aux plantes", starts_at: m.change(day: 26), ends_at: m.change(day: 27), all_day: true)
    add(vie, title: "Réunion du collectif", starts_at: m.change(day: 6, hour: 20), participants: @members)
    add(vie, title: "Four à bois — pain", starts_at: m.change(day: 15, hour: 17))
    add(vie, title: "Accueil groupe scolaire", starts_at: m.change(day: 19, hour: 9), ends_at: m.change(day: 19, hour: 16), participants: @members.first(2))
    add(vie, title: "Assemblée générale", starts_at: m.change(day: 12, hour: 18, min: 30), participants: @members)

    sign_in_as @user
    tag = ENV.fetch("SHOT_TAG", "after")

    # 1. Calendrier général — grille
    visit calendar_path(month: Date.current.strftime("%Y-%m"), scope: "everyone", view: "calendar", ancienne: 1)
    assert_selector "[data-testid=calendar-grid]", wait: ATTENTE_SERVEUR
    screenshot_responsive("cal-#{tag}-01-general-grid")

    # 2. Calendrier général — agenda
    visit calendar_path(month: Date.current.strftime("%Y-%m"), scope: "everyone", view: "agenda", ancienne: 1)
    assert_selector "[data-testid=calendar-agenda]", wait: ATTENTE_SERVEUR
    screenshot_responsive("cal-#{tag}-02-general-agenda")

    # 3. Composer modal (clic sur une case) — calendrier général (flaky : retry).
    day = Date.current.beginning_of_month + 9
    3.times do |i|
      visit calendar_path(month: Date.current.strftime("%Y-%m"), view: "calendar", ancienne: 1)
      assert_selector "[data-testid=calendar-grid]", wait: ATTENTE_SERVEUR
      wait_for_stimulus("schedule-grid")
      find("[data-testid=day-cell-#{day.iso8601}]").click
      break if page.has_selector?("[data-testid=schedule-composer-modal][open]", wait: ATTENTE_SERVEUR)
      puts "composer modal retry #{i + 1}"
    end
    if page.has_selector?("[data-testid=schedule-composer-modal][open]")
      screenshot_responsive("cal-#{tag}-03-composer-modal")
    else
      puts "composer modal shot skipped (flaky)"
    end

    # 4. Composer plein écran (rythme du formulaire)
    visit new_schedule_schedule_entry_path(cur, ancienne: 1)
    assert_selector "[data-testid=schedule-entry-form]", wait: ATTENTE_SERVEUR
    screenshot_fullpage("cal-#{tag}-04-composer-full")

    # 5. Détails d'événement — modale (flaky : retry).
    3.times do |i|
      visit calendar_path(month: Date.current.strftime("%Y-%m"), scope: "everyone", view: "calendar", ancienne: 1)
      assert_selector "[data-testid=calendar-grid]", wait: ATTENTE_SERVEUR
      begin
        within("[data-testid=calendar-grid]") { click_link "Réunion du collectif", match: :first }
      rescue Capybara::ElementNotFound
      end
      break if page.has_selector?("[data-testid=event-detail-modal]", wait: ATTENTE_SERVEUR)
      puts "detail modal retry #{i + 1}"
    end
    if page.has_selector?("[data-testid=event-detail-modal]")
      screenshot_responsive("cal-#{tag}-05-detail-modal")
    else
      puts "detail modal shot skipped (flaky)"
    end
  end
end
