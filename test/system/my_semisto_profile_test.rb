require "application_system_test_case"

# ISC-278/279 — écran « Mon Profil » : capture PR (profil rempli, avatar initiales,
# ville + position enregistrée, 3 compétences) + interactions clés vérifiées en vrai
# navigateur : toggle annuaire optimiste (le texte change) et ajout d'un tag au
# clavier. Nominatim n'est PAS appelé (coordonnées seedées via les champs cachés).
class MySemistoProfileTest < ApplicationSystemTestCase
  include PortailEnBancSysteme
  setup do
    @member = Member.create!(
      email: "jeanne.portail@example.com", name: "Jeanne Roux", locale: "fr",
      bio: "Animatrice en permaculture, passionnée de forêts comestibles.",
      phone: "+32 498 11 22 33", city: "Namur",
      latitude: 50.4674, longitude: 4.8720,
      expertise: [ "greffe de fruitiers", "permaculture", "design" ],
      visible_in_directory: false
    )
    @member.member_enrollments.create!(hub: hubs(:wallonie)) # gate ASBL #355 (#696)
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

  test "the profile screen renders filled, captures, and its toggle and tags work" do
    sign_in_portal
    visit my_semisto_profile_path(ancienne: 1)

    # Rendu rempli : titre, avatar initiales, position enregistrée, 3 compétences.
    assert_text I18n.t("my_semisto.profile.title")
    assert_selector "[data-testid=profile-form]"
    assert_selector "[data-testid=avatar]", text: "JR"
    assert_text I18n.t("my_semisto.profile.geocode.saved") # pastille position visible (lat/lng seedés)
    assert_selector "[data-testid=expertise-tags] .my-tag", count: 3
    freeze_animations
    screenshot_responsive "my-semisto-profil"

    # Toggle optimiste : au départ « non visible », après clic « apparaît dans l'annuaire ».
    within "[data-testid=visibility-status]" do
      assert_text I18n.t("my_semisto.profile.visibility.hidden")
    end
    find("[data-testid=visibility-switch]").click
    within "[data-testid=visibility-status]" do
      assert_text I18n.t("my_semisto.profile.visibility.visible")
    end
    assert @member.reload.visible_in_directory # persisté côté serveur

    # Ajout d'un tag au clavier (Entrée) → 4e compétence.
    tag_input = find("[data-my-semisto-tags-target='input']")
    tag_input.set("animation")
    tag_input.send_keys(:enter)
    assert_selector "[data-testid=expertise-tags] .my-tag", count: 4
    assert_selector "[data-testid=expertise-tags] .my-tag", text: "animation"
  end
end
