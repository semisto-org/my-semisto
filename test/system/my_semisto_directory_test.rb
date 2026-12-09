require "application_system_test_case"

# ISC-276/277 — captures PR de l'Annuaire : liste A→Z (≥4 membres opt-in, villes,
# tags), fiche modale, et vue carte Leaflet (≥2 épingles). Les assertions carte
# portent sur les ÉPINGLES (divIcons), jamais sur les tuiles CARTO — celles-ci
# peuvent ne pas charger en headless CI, la carte doit rester fonctionnelle.
class MySemistoDirectoryScreensTest < ApplicationSystemTestCase
  include PortailEnBancSysteme
  setup do
    @user = users(:one)
    @hub  = hubs(:wallonie)

    @amandine = member("Amandine Dubois", city: "Namur", bio: "Jardinière-forêt, pépiniériste.",
                       expertise: %w[greffe permaculture design animation], lat: 50.4674, lng: 4.8720)
    @bruno = member("Bruno Lefèvre", city: "Liège", bio: "Designer de jardins-forêts.",
                    expertise: %w[design cartographie], lat: 50.6402, lng: 5.5713)
    member("Chloé Petit", city: "Dinant", bio: "Animatrice pédagogique.", expertise: %w[animation])
    member("Farid Benali", city: "Namur", bio: "Arboriculteur.", expertise: %w[taille greffe])

    enroll(create_activity("Taille des fruitiers — hiver"), @amandine)
  end

  def member(name, city:, bio:, expertise:, lat: nil, lng: nil)
    Member.create!(email: "#{name.parameterize}@example.com", name: name, locale: "fr",
                   visible_in_directory: true, city: city, bio: bio, expertise: expertise,
                   latitude: lat, longitude: lng)
      .tap { |m| m.member_enrollments.create!(hub: hubs(:wallonie)) } # gate ASBL #355 (#696)
  end

  def create_activity(name)
    Project.create!(hub: @hub, name: name, kind: "academy", creator: @user, academy_status: "confirmed",
                    starts_on: Date.yesterday, ends_on: 12.days.from_now.to_date)
  end

  def enroll(activity, member)
    list = (activity.tools.find_by(kind: "participant_list") ||
            activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user)).root_recording
    contact = Contact.find_or_create_by!(hub: activity.hub, member: member) do |c|
      c.kind = "person"; c.first_name = member.name.split.first; c.last_name = member.name.split.last; c.email = member.email
    end
    Recording.compose!(bucket: activity, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, status: "registered"), title: contact.display_name)
  end

  def sign_in_portal(member = @amandine)
    visit my_semisto_verify_path(token: MySemisto::Token.login_link(member))
  end

  def freeze_animations
    page.execute_script(<<~JS)
      const style = document.createElement("style");
      style.innerHTML = "*, *::before, *::after { animation: none !important; transition: none !important; }";
      document.head.appendChild(style);
    JS
  end

  test "the directory list, a member fiche and the map get captured" do
    sign_in_portal
    visit my_semisto_directory_path

    # Liste A→Z — noms, villes, tags visibles.
    assert_text "Amandine Dubois"
    assert_text "Bruno Lefèvre"
    assert_selector ".my-letter", minimum: 3
    assert_text "greffe"
    freeze_animations
    screenshot_responsive "my-semisto-annuaire"

    # Fiche modale — clic sur une carte → dialog ouvert.
    first("[data-testid=dir-card]").click
    assert_selector "[data-testid=dir-fiche]"
    assert_text "Taille des fruitiers — hiver" # activité suivie
    freeze_animations
    screenshot_responsive "my-semisto-fiche-membre"
    find("[data-testid=dir-fiche-close]").click

    # Vue carte — bascule → attendre le rendu Leaflet (épingles, pas les tuiles).
    find("[data-testid=dir-view-map]").click
    assert_selector ".leaflet-container", wait: 10
    assert_selector ".leaflet-marker-icon", minimum: 2, wait: 10
    assert_text I18n.t("my_semisto.directory.map.badge", count: 2)
    freeze_animations
    screenshot_responsive "my-semisto-annuaire-carte"
  end
end
